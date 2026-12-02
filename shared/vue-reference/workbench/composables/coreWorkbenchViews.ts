import { ref } from "vue";
import type { Ref } from "vue";
import type {
  Conversation,FlareImClient,Message,ViewUpdate
} from "@flare-im/sdk/web";
import {
  conversationFromJson
} from "@flare-im/sdk/web";
import { withTimeout } from "@flare-im/vue-ui/utils";

import {
  CONVERSATION_LIST_VIEW_OPEN_TIMEOUT_MS,
  type ConversationFilter,
  INITIAL_HISTORY_REPAIR_MAX_PAGES,
  INITIAL_HISTORY_REPAIR_SYNC_LIMIT,
  type LoadOlderMessagesOptions,
  MESSAGE_PAGE_SIZE,
  MESSAGE_SYNC_TIMEOUT_MS,
  SYNC_CONVERSATION_SUMMARIES_TIMEOUT_MS,
  TIMELINE_OPEN_TIMEOUT_MS,
  type ViewDeltaOperation,
  type ViewDeltaPayload,
  sdkOperationTimeoutError,
} from "./coreClientSupport";

export function createCoreWorkbenchViews({
  client,
  conversationFilters,
  activeConversationId,
  conversations,
  messages,
  messageSyncing,
  messageSyncError,
  totalUnread,
  pinnedMessages,
  messageHasMore,
  currentSnapshotReadSeq,
  log,
  refreshDerivedState,
  beginMessageOpening,
  finishMessageOpening,
  errorMessage,
  loadingOlderMessages,
}: {
  client: FlareImClient;
  conversationFilters: { filter: ConversationFilter; includeArchived: boolean; conversationType: string; };
  activeConversationId: Ref<string, string>;
  conversations: Ref<Conversation[]>;
  messages: Ref<Message[]>;
  messageSyncing: Ref<boolean, boolean>;
  messageSyncError: Ref<string, string>;
  totalUnread: Ref<number, number>;
  pinnedMessages: Ref<Message[]>;
  messageHasMore: Ref<boolean, boolean>;
  currentSnapshotReadSeq: (conversationId: string) => number;
  log: (label: string, detail?: string) => void;
  refreshDerivedState: () => void;
  beginMessageOpening: () => void;
  finishMessageOpening: (conversationId: string) => void;
  errorMessage: (error: unknown) => string;
  loadingOlderMessages: Ref<boolean>;
}) {
  let pendingConversationSummarySync: Promise<void> | undefined;
  let conversationListViewId = "";
  // revision：已应用到 messages 的视图版本号。view.updated 按版本号逐次加 1 推来，跳号时取快照整体替换。
  let activeTimelineView: { conversationId: string; viewId: string; revision: number } | null = null;
  let markReadTimer: ReturnType<typeof setTimeout> | undefined;
  let markReadInFlight: Promise<void> | undefined;
  const activeTimelineAtBottom = ref(true);
  const lastMarkedReadSeqByConversation = new Map<string, number>();
  const initialHistoryRepairTried = new Set<string>();

  function canApplyConversationListView(): boolean {
    return conversationFilters.filter === "all"
      && !conversationFilters.includeArchived
      && !conversationFilters.conversationType;
  }

  function applyConversationListViewSnapshot(snapshot: {
    conversations: readonly Conversation[];
    totalUnread?: number;
  }): void {
    if (!canApplyConversationListView()) return;
    const authoritative = snapshot.conversations
      .filter((item) => item.conversationId.trim())
      .map((item) => ({ ...item }));
    conversations.value = authoritative;
    ensureActiveConversationSelection();
    refreshDerivedState();
    if (snapshot.totalUnread !== undefined) {
      totalUnread.value = Math.max(0, Number(snapshot.totalUnread) || 0);
    }
  }

  function applyTimelineViewSnapshot(viewId: string, snapshot: {
    conversation?: Conversation;
    messages: readonly Message[];
    hasOlder: boolean;
  }, revision: number): void {
    const activeView = activeTimelineView;
    if (!activeView || viewId !== activeView.viewId) return;
    activeView.revision = revision;
    const conversationId = (
      snapshot.conversation?.conversationId
      ?? snapshot.messages.find((message) => message.conversationId?.trim())?.conversationId
      ?? ""
    ).trim();
    const targetId = activeView.conversationId;
    if (conversationId && conversationId !== targetId) return;
    if (targetId !== activeConversationId.value.trim()) return;

    messages.value = [...snapshot.messages];
    messageHasMore.value = snapshot.hasOlder;
    refreshDerivedState();
    scheduleVisibleMarkRead("timeline_snapshot");
  }

  function applyViewSnapshot(viewId: string, snapshot: ViewUpdate["snapshot"], revision: number): void {
    if (!snapshot) return;
    if (snapshot.viewType === "conversationList") {
      if (viewId !== conversationListViewId) return;
      applyConversationListViewSnapshot(snapshot.data);
      return;
    }
    if (snapshot.viewType === "timeline") {
      applyTimelineViewSnapshot(viewId, snapshot.data, revision);
    }
  }

  function boundedDeltaIndex(index: number, length: number): number {
    if (!Number.isFinite(index)) return length;
    return Math.max(0, Math.min(Math.trunc(index), length));
  }

  function applyIndexedDeltaOps<T>(
    current: readonly T[],
    ops: readonly ViewDeltaOperation[],
    keyOf: (item: T) => string,
    decodeItem: (op: ViewDeltaOperation) => T | undefined,
  ): T[] {
    const next = [...current];
    const indexByKey = (key: string) => next.findIndex((item) => keyOf(item) === key);
    for (const op of ops) {
      const key = op.key.trim();
      if (!key) continue;
      if (op.op === "remove") {
        const existingIndex = indexByKey(key);
        if (existingIndex >= 0) next.splice(existingIndex, 1);
        continue;
      }
      if (op.op === "move") {
        const existingIndex = indexByKey(key);
        if (existingIndex < 0) continue;
        const [item] = next.splice(existingIndex, 1);
        next.splice(boundedDeltaIndex(op.index, next.length), 0, item);
        continue;
      }
      const item = decodeItem(op);
      if (!item) continue;
      const existingIndex = indexByKey(key);
      if (op.op === "insert") {
        if (existingIndex >= 0) next.splice(existingIndex, 1);
        next.splice(boundedDeltaIndex(op.index, next.length), 0, item);
        continue;
      }
      if (op.op === "update" && existingIndex >= 0) {
        next[existingIndex] = item;
      }
    }
    return next;
  }

  function decodeConversationDeltaItem(op: ViewDeltaOperation): Conversation | undefined {
    if (!op.item) return undefined;
    const item = conversationFromJson(op.item);
    return item.conversationId.trim() === op.key.trim() ? { ...item } : undefined;
  }

  function applyConversationListViewDelta(viewId: string, delta: ViewDeltaPayload): void {
    if (viewId !== conversationListViewId || delta.viewType !== "conversationList") return;
    if (!canApplyConversationListView()) return;
    conversations.value = applyIndexedDeltaOps(
      conversations.value,
      delta.ops ?? [],
      (item) => item.conversationId.trim(),
      decodeConversationDeltaItem,
    );
    ensureActiveConversationSelection();
    refreshDerivedState();
    if (delta.totalUnread !== undefined) {
      totalUnread.value = Math.max(0, Number(delta.totalUnread) || 0);
    }
  }

  /** 时间线增量使用核心提供的 timelineKey。 */
  function timelineRowKey(message: Message): string {
    return message.timelineKey;
  }

  /**
   * 按核心视图的增量规则应用：删 remove；原位替换 upsert；prepend 放最前、append 放最后；
   * reorder 非空时按它重排；最后取三个状态字段与 conversation。
   */
  function applyTimelineViewDelta(viewId: string, delta: ViewDeltaPayload): void {
    const activeView = activeTimelineView;
    if (!activeView || viewId !== activeView.viewId || delta.viewType !== "timeline") return;
    const targetId = activeView.conversationId;
    if (targetId !== activeConversationId.value.trim()) return;
    const removed = new Set(delta.remove ?? []);
    const upserts = new Map((delta.upsert ?? []).map((message) => [timelineRowKey(message), message]));
    let next = messages.value
      .filter((message) => !removed.has(timelineRowKey(message)))
      .map((message) => upserts.get(timelineRowKey(message)) ?? message);
    next = [...(delta.prepend ?? []), ...next, ...(delta.append ?? [])];
    if (delta.reorder) {
      const byKey = new Map(next.map((message) => [timelineRowKey(message), message]));
      next = delta.reorder.flatMap((key) => {
        const message = byKey.get(key);
        return message ? [message] : [];
      });
    }
    messages.value = next;
    if (delta.hasOlder !== undefined) {
      messageHasMore.value = delta.hasOlder;
    }
    refreshDerivedState();
    scheduleVisibleMarkRead("timeline_delta");
  }

  /** 版本号跳了（或翻页的结果还没随事件到达）：取当前快照整体替换。 */
  async function resyncTimelineView(viewId: string, reason: string): Promise<void> {
    try {
      const response = await client.views.timelineSnapshot({ viewId });
      const activeView = activeTimelineView;
      if (!activeView || activeView.viewId !== viewId || response.revision < activeView.revision) return;
      applyViewSnapshot(viewId, response.snapshot, response.revision);
      log("view_timeline_snapshot", `${reason}:${viewId}:${response.revision}`);
    } catch (error) {
      log("view_timeline_snapshot_failed", `${reason}:${viewId}: ${errorMessage(error)}`);
    }
  }

  function applyViewDelta(viewId: string, delta: ViewUpdate["delta"]): void {
    if (!delta) return;
    if (delta.viewType === "conversationList") {
      applyConversationListViewDelta(viewId, delta);
      return;
    }
    if (delta.viewType === "timeline") {
      applyTimelineViewDelta(viewId, delta);
    }
  }

  function handleViewUpdate(update: ViewUpdate): void {
    const activeView = activeTimelineView;
    if (activeView && update.viewId === activeView.viewId) {
      if (update.revision <= activeView.revision) return;
      if (update.revision !== activeView.revision + 1) {
        void resyncTimelineView(update.viewId, "revision_gap");
        return;
      }
      activeView.revision = update.revision;
    }
    if (update.kind === "delta") {
      applyViewDelta(update.viewId, update.delta);
      return;
    }
    applyViewSnapshot(update.viewId, update.snapshot, update.revision);
  }

  async function openConversationListView(reason: string): Promise<void> {
    if (conversationListViewId || !canApplyConversationListView()) return;
    try {
      const response = await withTimeout(
        Promise.resolve().then(() => client.views.openConversationList({ conversationLimit: 100 })),
        CONVERSATION_LIST_VIEW_OPEN_TIMEOUT_MS,
        () => sdkOperationTimeoutError("view.conversation_list.open", CONVERSATION_LIST_VIEW_OPEN_TIMEOUT_MS),
      );
      conversationListViewId = response.viewId;
      applyViewSnapshot(response.viewId, response.snapshot, response.revision);
      log("view_conversations_open", `${reason}:${conversationListViewId}`);
    } catch (error) {
      log("view_conversations_open_failed", `${reason}: ${errorMessage(error)}`);
    }
  }

  async function openTimelineView(conversationId: string, reason: string, options: { force?: boolean } = {}): Promise<void> {
    const targetId = conversationId.trim();
    if (!targetId) return;
    if (activeTimelineView?.conversationId === targetId && !options.force) return;
    const replacingDifferentConversation = Boolean(
      activeTimelineView?.conversationId && activeTimelineView.conversationId !== targetId,
    );
    await closeActiveTimelineView(`replace:${reason}`);
    if (replacingDifferentConversation && activeConversationId.value.trim() === targetId) {
      messages.value = [];
      pinnedMessages.value = [];
      messageHasMore.value = true;
      refreshDerivedState();
    }
    try {
      const response = await withTimeout(
        client.views.openTimeline({
          conversationId: targetId,
          messageLimit: MESSAGE_PAGE_SIZE,
        }),
        TIMELINE_OPEN_TIMEOUT_MS,
        () => sdkOperationTimeoutError("view.timeline.open", TIMELINE_OPEN_TIMEOUT_MS),
      );
      activeTimelineView = { conversationId: targetId, viewId: response.viewId, revision: response.revision };
      applyViewSnapshot(response.viewId, response.snapshot, response.revision);
      log("view_timeline_open", `${reason}:${targetId}:${response.viewId}`);
    } catch (error) {
      log("view_timeline_open_failed", `${reason}:${targetId}: ${errorMessage(error)}`);
      throw error;
    }
  }

  function activeTimelineSeqStats(conversationId: string): { count: number; minSeq: number } {
    const targetId = conversationId.trim();
    if (!targetId) return { count: 0, minSeq: Number.POSITIVE_INFINITY };
    const activeMessages = messages.value.filter((message) => message.conversationId === targetId);
    const minSeq = activeMessages.reduce((min, message) => {
      const seq = Number(message.conversationSeq) || 0;
      return seq > 0 ? Math.min(min, seq) : min;
    }, Number.POSITIVE_INFINITY);
    return { count: activeMessages.length, minSeq };
  }

  /**
   * 只在打开后**确实不够用**时才回填，不能只看「没加载到第 1 条」。
   *
   * 原条件是 `minSeq > 1`，对任何有历史的会话都恒成立：2 万条消息的会话每次打开
   * 都会同步拉最多 8 页 × 200 = 1600 条。这些批量读占满 WASM 的单槽 invoke 链，
   * 用户开完会话的**第一次发送**只能排队 —— 实测 Enter→上屏 1299ms，
   * 而同一会话里的第二次发送只要 61ms。乐观上屏本该是零等待的。
   *
   * 回填要保住的是另一件事：本地库太空时打开只拿到零星几条，时间线短到没法滚动，
   * 服务端的历史回填能力就一次都不会被调用。所以判据改成「这一页都没装满」——
   * 那才是真的不够用；装满了就交给用户滚动时的懒加载。
   */
  function shouldRepairInitialTimelineHistory(conversationId: string): boolean {
    const targetId = conversationId.trim();
    if (!targetId || initialHistoryRepairTried.has(targetId)) return false;
    const stats = activeTimelineSeqStats(targetId);
    if (stats.count === 0) return false;
    if (stats.count >= MESSAGE_PAGE_SIZE) return false;
    return Number.isFinite(stats.minSeq) && stats.minSeq > 1;
  }

  async function repairInitialTimelineHistoryIfNeeded(conversationId: string, reason: string): Promise<void> {
    const targetId = conversationId.trim();
    if (!shouldRepairInitialTimelineHistory(targetId)) return;
    initialHistoryRepairTried.add(targetId);
    try {
      let repairedPages = 0;
      for (let page = 0; page < INITIAL_HISTORY_REPAIR_MAX_PAGES; page += 1) {
        const before = activeTimelineSeqStats(targetId);
        if (!Number.isFinite(before.minSeq) || before.minSeq <= 1) break;
        await loadOlderMessages({ force: true, limit: INITIAL_HISTORY_REPAIR_SYNC_LIMIT });
        const after = activeTimelineSeqStats(targetId);
        if (after.count <= before.count && after.minSeq >= before.minSeq) break;
        repairedPages += 1;
        if (!messageHasMore.value) break;
      }
      if (repairedPages > 0) {
        const stats = activeTimelineSeqStats(targetId);
        log("view_timeline_history_repair", `${targetId}:min_seq_gap:${repairedPages}:${stats.count}`);
      }
    } catch (error) {
      log("view_timeline_history_repair_failed", `${targetId}: ${errorMessage(error)}`);
    }
  }

  async function closeActiveTimelineView(reason: string): Promise<void> {
    const current = activeTimelineView;
    if (!current) return;
    activeTimelineView = null;
    try {
      await client.views.close({ viewId: current.viewId });
      log("view_timeline_close", `${reason}:${current.conversationId}:${current.viewId}`);
    } catch (error) {
      log("view_timeline_close_failed", `${reason}:${current.conversationId}: ${errorMessage(error)}`);
    }
  }

  async function closeConversationListView(reason: string): Promise<void> {
    const viewId = conversationListViewId;
    if (!viewId) return;
    conversationListViewId = "";
    try {
      await client.views.close({ viewId });
      log("view_conversations_close", `${reason}:${viewId}`);
    } catch (error) {
      log("view_conversations_close_failed", `${reason}:${viewId}: ${errorMessage(error)}`);
    }
  }

  async function unsubscribeAllEvents(reason: string): Promise<void> {
    try {
      await client.events.unsubscribeAll();
      log("events_unsubscribe_all", reason);
    } catch (error) {
      log("events_unsubscribe_all_failed", `${reason}: ${errorMessage(error)}`);
    }
  }

  async function closeOpenViews(reason: string): Promise<void> {
    await closeActiveTimelineView(reason);
    await closeConversationListView(reason);
  }

  async function disposeOpenViewsAndEvents(reason: string): Promise<void> {
    await closeOpenViews(reason);
    await unsubscribeAllEvents(reason);
  }

  function ensureActiveConversationSelection(): void {
    const current = activeConversationId.value.trim();
    if (!current) {
      return;
    }
    if (!conversations.value.some((item) => item.conversationId === current)) {
      activeConversationId.value = "";
    }
  }

  async function markConversationRead(conversationId: string): Promise<number> {
    const targetId = conversationId.trim();
    if (!targetId) return 0;
    const readSeq = currentSnapshotReadSeq(targetId);
    if (readSeq <= 0) return 0;
    await client.conversations.markConversationRead({ conversationId: targetId, readSeq });
    return readSeq;
  }

  function patchConversationReadState(conversationId: string, readSeq: number): void {
    let changed = false;
    conversations.value = conversations.value.map((item) => {
      if (item.conversationId !== conversationId) return item;
      changed = true;
      return {
        ...item,
        unreadCount: 0,
        lastReadSeq: Math.max(Number(item.lastReadSeq) || 0, readSeq),
      };
    });
    if (changed) {
      refreshDerivedState();
    }
  }

  function setActiveTimelineAtBottom(atBottom: boolean): void {
    activeTimelineAtBottom.value = atBottom;
    if (atBottom) {
      scheduleVisibleMarkRead("bottom_visible");
    }
  }

  function scheduleVisibleMarkRead(reason: string): void {
    if (!activeTimelineAtBottom.value || !activeConversationId.value.trim()) return;
    if (markReadTimer) clearTimeout(markReadTimer);
    markReadTimer = setTimeout(() => {
      markReadTimer = undefined;
      void markActiveConversationVisibleRead(reason);
    }, 80);
  }

  async function markActiveConversationVisibleRead(reason: string): Promise<void> {
    if (markReadInFlight) {
      await markReadInFlight;
    }
    if (!activeTimelineAtBottom.value) return;
    const conversationId = activeConversationId.value.trim();
    if (!conversationId) return;
    const readSeq = currentSnapshotReadSeq(conversationId);
    if (readSeq <= 0) return;
    if ((lastMarkedReadSeqByConversation.get(conversationId) ?? 0) >= readSeq) return;
    markReadInFlight = (async () => {
      const appliedSeq = await markConversationRead(conversationId);
      lastMarkedReadSeqByConversation.set(conversationId, appliedSeq);
      patchConversationReadState(conversationId, appliedSeq);
      log("mark_read_visible", `${reason}:${conversationId}:${appliedSeq}`);
    })().catch((error) => {
      log("mark_read_visible_failed", `${reason}: ${errorMessage(error)}`);
    }).finally(() => {
      markReadInFlight = undefined;
    });
    await markReadInFlight;
  }

  async function enterActiveConversation(reason: string): Promise<void> {
    const conversationId = activeConversationId.value.trim();
    if (!conversationId) return;
    beginMessageOpening();
    messageSyncing.value = true;
    messageSyncError.value = "";
    try {
      await openTimelineView(conversationId, reason);
      void repairInitialTimelineHistoryIfNeeded(conversationId, reason);
    } catch (error) {
      messageSyncError.value = errorMessage(error);
      log("message_open_failed", `${reason}:${conversationId}: ${messageSyncError.value}`);
    } finally {
      finishMessageOpening(conversationId);
      messageSyncing.value = false;
    }
    await markConversationRead(conversationId).catch((error) => {
      log("mark_read_failed", `${reason}: ${errorMessage(error)}`);
    });
    scheduleVisibleMarkRead(reason);
  }

  async function syncMessagesFromKnownCursor(conversationId: string, limit = MESSAGE_PAGE_SIZE): Promise<void> {
    if (!conversationId) return;
    await withTimeout(
      client.sync.syncMessages({ conversationId, lastSeq: 0, limit }),
      MESSAGE_SYNC_TIMEOUT_MS,
      () => sdkOperationTimeoutError("sync.messages", MESSAGE_SYNC_TIMEOUT_MS),
    );
  }

  function syncConversationSummaries(): Promise<void> {
    if (!pendingConversationSummarySync) {
      pendingConversationSummarySync = withTimeout(
        Promise.resolve().then(() => client.sync.syncConversationSummaries()),
        SYNC_CONVERSATION_SUMMARIES_TIMEOUT_MS,
        () => sdkOperationTimeoutError("sync.conversation_summaries", SYNC_CONVERSATION_SUMMARIES_TIMEOUT_MS),
      )
        .finally(() => {
          pendingConversationSummarySync = undefined;
        });
    }
    return pendingConversationSummarySync;
  }

  async function loadOlderMessages(options: LoadOlderMessagesOptions = {}): Promise<void> {
    const conversationId = activeConversationId.value.trim();
    const activeView = activeTimelineView;
    if (
      !conversationId
      || !activeView
      || activeView.conversationId !== conversationId
      || loadingOlderMessages.value
      || (!options.force && !messageHasMore.value)
    ) {
      return;
    }
    loadingOlderMessages.value = true;
    messageSyncError.value = "";
    try {
      const response = await client.views.loadOlderTimeline({
        viewId: activeView.viewId,
        messageLimit: options.limit ?? MESSAGE_PAGE_SIZE,
      });
      if (
        activeConversationId.value.trim() !== conversationId
        || activeTimelineView?.viewId !== response.viewId
      ) {
        return;
      }
      // 这一页只经 view.updated 推来；返回值说它在哪个版本里。事件还没到时取快照，保证返回前已应用。
      if ((activeTimelineView?.revision ?? 0) < response.revision) {
        await resyncTimelineView(response.viewId, "load_older");
      } else {
        refreshDerivedState();
      }
      log("view_timeline_load_older", `${conversationId}:${response.loadedCount}:${response.revision}`);
    } catch (error) {
      messageSyncError.value = errorMessage(error);
      log("message_sync_failed", messageSyncError.value);
      throw error;
    } finally {
      loadingOlderMessages.value = false;
    }
  }


  function hasActiveTimeline(conversationId: string): boolean {
    return activeTimelineView?.conversationId === conversationId;
  }

  function resetViewTracking(): void {
    conversationListViewId = "";
    activeTimelineView = null;
  }

  function cancelPendingMarkRead(): void {
    if (markReadTimer) {
      clearTimeout(markReadTimer);
      markReadTimer = undefined;
    }
  }

  return {
    applyConversationListViewSnapshot,
    handleViewUpdate,
    openConversationListView,
    openTimelineView,
    closeOpenViews,
    disposeOpenViewsAndEvents,
    ensureActiveConversationSelection,
    markConversationRead,
    setActiveTimelineAtBottom,
    enterActiveConversation,
    syncMessagesFromKnownCursor,
    syncConversationSummaries,
    loadOlderMessages,
    hasActiveTimeline,
    resetViewTracking,
    cancelPendingMarkRead,
  };
}
