import { computed, onBeforeUnmount, ref, watch, type Ref } from "vue";
import type { ConnectionStatus, FlareImClient } from "@flare-im/sdk/web";
import { FlareConnectionRefresh } from "@flare-im/vue-ui/utils";
import type { IncomingMessageHint, PresenceChangedHint } from "./useFlareSessionBridge";
import {
  INCOMING_CONVERSATION_REFRESH_DEBOUNCE_MS,
  REALTIME_SAFETY_POLL_AFTER_SEND_QUIET_MS,
  REALTIME_SAFETY_POLL_BACKOFF_BASE_MS,
  REALTIME_SAFETY_POLL_BACKOFF_MAX_MS,
  REALTIME_SAFETY_POLL_INTERVAL_MS,
  presenceStatusFromCoreDto,
  type ConversationRefreshOptions,
  type MessageRefreshOptions,
} from "./coreClientSupport";

export function createCoreWorkbenchRealtime(input: {
  client: FlareImClient;
  activeConversationId: Readonly<Ref<string>>;
  currentUserId: Readonly<Ref<string>>;
  connectionPhase: Readonly<Ref<ConnectionStatus["phase"] | "idle">>;
  loggedIn: Readonly<Ref<boolean>>;
  messageOpening: Readonly<Ref<boolean>>;
  messageSyncing: Readonly<Ref<boolean>>;
  loadingOlderMessages: Readonly<Ref<boolean>>;
  outgoingActivity: Readonly<{ lastSendAt: number; activeSends: number }>;
  syncMessagesFromKnownCursor: (conversationId: string) => Promise<void>;
  hasActiveTimeline: (conversationId: string) => boolean;
  refreshConversations: (options: ConversationRefreshOptions) => Promise<void>;
  refreshMessages: (conversationId: string, options: MessageRefreshOptions) => Promise<void>;
  log: (label: string, detail?: string) => void;
  errorMessage: (error: unknown) => string;
}) {
  const {
    client,
    activeConversationId,
    currentUserId,
    connectionPhase,
    loggedIn,
    messageOpening,
    messageSyncing,
    loadingOlderMessages,
    outgoingActivity,
    syncMessagesFromKnownCursor,
    hasActiveTimeline,
    refreshConversations,
    refreshMessages,
    log,
    errorMessage,
  } = input;

  // Receive-side typing indicator. The Rust core aggregates inbound per-user typing into
  // TypingAggregate events (with TTL + auto-expiry), so here we only mirror the latest live
  // set per conversation; no client-side timer needed.
  const typingUsersByConversation = ref<Map<string, string[]>>(new Map());
  const activeConversationTypingUsers = computed<string[]>(() => {
    const list = typingUsersByConversation.value.get(activeConversationId.value) ?? [];
    const self = currentUserId.value;
    return self ? list.filter((id) => id !== self) : list;
  });
  const typingAggregateSub = client.events.onTypingAggregateChanged((event) => {
    const next = new Map(typingUsersByConversation.value);
    const ids = event.typingUserIds ?? [];
    if (ids.length > 0) {
      next.set(event.conversationId, ids);
    } else {
      next.delete(event.conversationId);
    }
    typingUsersByConversation.value = next;
  });
  onBeforeUnmount(() => typingAggregateSub.unsubscribe());
  const peerPresence = ref<Record<string, string>>({});

  let realtimeSafetyPollTimer: number | undefined;
  let realtimeSafetyPollInFlight = false;
  let realtimeSafetyPollFailureCount = 0;
  let realtimeSafetyPollNextAt = 0;
  let incomingConversationRefreshTimer: number | undefined;
  let incomingConversationRefreshInFlight = false;

  // What a reconnect owes is the kit's rule (`FlareConnectionRefresh`, shared with the native kits): a gap drops
  // what nobody could correct while the link was down (who is typing), and coming back online subscribes to and
  // reads again the presence the gap may have missed.
  const connectionRefresh = new FlareConnectionRefresh();
  watch(connectionPhase, (phase) => {
    const work = connectionRefresh.observe(phase);
    if (work.dropStaleBeliefs) typingUsersByConversation.value = new Map();
    if (work.resubscribe || work.reread) {
      for (const peerUserId of Object.keys(peerPresence.value)) void refreshActivePeerPresence(peerUserId);
    }
  });

  function isDocumentVisible(): boolean {
    if (typeof document === "undefined") return true;
    return document.visibilityState === "visible";
  }

  function isRealtimeRefreshConnectionReady(): boolean {
    return connectionPhase.value === "online";
  }

  function startRealtimeSafetyPoll(): void {
    if (typeof window === "undefined" || realtimeSafetyPollTimer) return;
    realtimeSafetyPollTimer = window.setInterval(() => {
      void refreshActiveConversationFromServer("safety_poll");
    }, REALTIME_SAFETY_POLL_INTERVAL_MS);
  }

  async function refreshActiveConversationFromServer(reason: string): Promise<void> {
    if (realtimeSafetyPollInFlight) return;
    if (outgoingActivity.activeSends > 0) return;
    if (Date.now() - outgoingActivity.lastSendAt < REALTIME_SAFETY_POLL_AFTER_SEND_QUIET_MS) return;
    if (Date.now() < realtimeSafetyPollNextAt) return;
    if (!loggedIn.value || !isRealtimeRefreshConnectionReady()) return;
    if (!isDocumentVisible()) return;
    const conversationId = activeConversationId.value.trim();
    if (!conversationId) return;
    if (messageOpening.value || messageSyncing.value || loadingOlderMessages.value) return;
    realtimeSafetyPollInFlight = true;
    try {
      await client.sync.syncConversation({ conversationId });
      await syncMessagesFromKnownCursor(conversationId);
      await refreshConversations({ silent: true });
      // 活动会话已有打开的时间线视图时，不做破坏性的全量 close+open 重开：
      // syncMessagesFromKnownCursor 已把新消息灌入 core，core 观察视图会以 delta
      // (applyTimelineViewDelta) 实时增量刷新已打开的视图。每 12s 无条件全量重开会
      // 反复 close+open 时间线，占满 WASM 单槽 invoke 链，导致 message.send 排不进而 30s
      // 超时、进来的推送也渲染不出（线上表现：双方在线互发都收不到）。仅当视图缺失/错位
      // （无 activeTimelineView 或指向别的会话）时才作为安全网重开。
      if (!hasActiveTimeline(conversationId)) {
        await refreshMessages(conversationId, { silent: true });
      }
      realtimeSafetyPollFailureCount = 0;
      realtimeSafetyPollNextAt = 0;
    } catch (error) {
      realtimeSafetyPollFailureCount += 1;
      realtimeSafetyPollNextAt = Date.now() + Math.min(
        REALTIME_SAFETY_POLL_BACKOFF_MAX_MS,
        REALTIME_SAFETY_POLL_BACKOFF_BASE_MS * (2 ** Math.min(realtimeSafetyPollFailureCount - 1, 4)),
      );
      log("realtime_refresh_failed", `${reason}:${conversationId}: ${errorMessage(error)}`);
    } finally {
      realtimeSafetyPollInFlight = false;
    }
  }

  function scheduleIncomingConversationRefresh(reason: string): void {
    if (!loggedIn.value) return;
    if (typeof window === "undefined") {
      void refreshIncomingConversationSummary(reason);
      return;
    }
    if (incomingConversationRefreshTimer !== undefined) {
      window.clearTimeout(incomingConversationRefreshTimer);
    }
    incomingConversationRefreshTimer = window.setTimeout(() => {
      incomingConversationRefreshTimer = undefined;
      void refreshIncomingConversationSummary(reason);
    }, INCOMING_CONVERSATION_REFRESH_DEBOUNCE_MS);
  }

  async function refreshIncomingConversationSummary(reason: string): Promise<void> {
    if (incomingConversationRefreshInFlight) return;
    incomingConversationRefreshInFlight = true;
    try {
      await refreshConversations({ silent: true });
    } catch (error) {
      log("incoming_conversation_refresh_failed", `${reason}: ${errorMessage(error)}`);
    } finally {
      incomingConversationRefreshInFlight = false;
    }
  }

  // 新消息的提示由引擎决定并经 notification.present 交给宿主（各 app 的 MessageAlerts），这里只安排会话列表刷新。
  function handleIncomingMessage(_hint: IncomingMessageHint): void {
    scheduleIncomingConversationRefresh("incoming_message");
    // 活动会话的时间线由 core 观察视图 delta(applyTimelineViewDelta)实时增量渲染,不在这里做
    // 全量重开(close+open)——那会撕毁/重建视图造成抖动与消息闪烁。对账交给 12s 安全轮询兜底。
  }

  async function refreshActivePeerPresence(peerUserId: string): Promise<string> {
    if (!peerUserId) return "offline";
    try {
      const dto = await client.presence.getUserPresence({ userId: peerUserId });
      await client.presence.subscribeUserPresence({ userIds: [peerUserId] });
      const status = presenceStatusFromCoreDto(dto);
      peerPresence.value = { ...peerPresence.value, [peerUserId]: status };
      if (/busy|dnd/i.test(status)) return "busy";
      if (/offline|away|invisible/i.test(status)) return "offline";
      return "online";
    } catch (error) {
      log("presence_refresh_failed", `${peerUserId}: ${errorMessage(error)}`);
      return peerPresence.value[peerUserId] ?? "offline";
    }
  }

  function applyPresenceChanged(event: PresenceChangedHint): void {
    const userId = String(event.userId ?? "").trim();
    if (!userId) return;
    const status = presenceStatusFromCoreDto(event);
    peerPresence.value = { ...peerPresence.value, [userId]: status };
  }

  function stopRealtimeRefresh(): void {
    if (incomingConversationRefreshTimer !== undefined) {
      clearTimeout(incomingConversationRefreshTimer);
      incomingConversationRefreshTimer = undefined;
    }
    if (realtimeSafetyPollTimer) {
      clearInterval(realtimeSafetyPollTimer);
      realtimeSafetyPollTimer = undefined;
    }
  }

  return {
    activeConversationTypingUsers,
    peerPresence,
    handleIncomingMessage,
    applyPresenceChanged,
    refreshActivePeerPresence,
    startRealtimeSafetyPoll,
    stopRealtimeRefresh,
  };
}
