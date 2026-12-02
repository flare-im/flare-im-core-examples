import { nextTick,onBeforeUnmount,watch,type Ref } from "vue";
import { onBeforeRouteLeave } from "vue-router";
import type { FlareMessageList } from "@flare-im/vue-ui/components";
import { useFlareWorkbenchUi } from "../../composables/useFlareWorkbenchUi";
import { locateTimelineMessage } from "../shared/locateTimelineMessage";
import { describeSdkError } from "../../shared/errors/describeSdkError";
import { useFlareI18n } from "../shared/i18n";
import { useToast } from "../ui/toast";
import type { FlareSdkContext } from "../sdk/flareSdkContext";

const PEER_PRESENCE_REFRESH_DELAY_MS = 5_000;
const MESSAGE_LOCATE_MAX_OLDER_LOADS = 48;

export function useChatTimeline({
  sdk, messageListRef, chatContentTab, composerText, replyMessageId, editingMessageId, composerPanel,
  peerPresenceStatus, pinnedCount, resolvePeerUserId, mapPresenceStatus, setComposerTextSilently,
  flushComposerDraftNow, cancelScheduledDraft, exitMultiSelect, refreshVisibleMediaDownloadStates,
}: {
  sdk: FlareSdkContext;
  messageListRef: Ref<InstanceType<typeof FlareMessageList> | null>;
  chatContentTab: Ref<"messages" | "pin">;
  composerText: Ref<string>;
  replyMessageId: Ref<string>;
  editingMessageId: Ref<string>;
  composerPanel: Ref<"emoji" | "sticker" | "more" | null>;
  peerPresenceStatus: Ref<"online" | "offline" | "busy">;
  pinnedCount: Readonly<Ref<number>>;
  resolvePeerUserId: () => string;
  mapPresenceStatus: (status: string) => "online" | "offline" | "busy";
  setComposerTextSilently: (text: string) => void;
  flushComposerDraftNow: (conversationId?: string, draft?: string) => Promise<void>;
  cancelScheduledDraft: () => void;
  exitMultiSelect: () => void;
  refreshVisibleMediaDownloadStates: () => Promise<void>;
}) {
  const { t } = useFlareI18n();
  const message = useToast();

  const workbenchUi = useFlareWorkbenchUi();

  let scrollBottomFrame: number | undefined;
  let scrollBottomTimer: number | undefined;
  let peerPresenceRefreshTimer: number | undefined;

  function clearScrollBottomRetry(): void {
    if (scrollBottomFrame !== undefined) {
      window.cancelAnimationFrame(scrollBottomFrame);
      scrollBottomFrame = undefined;
    }
    if (scrollBottomTimer !== undefined) {
      window.clearTimeout(scrollBottomTimer);
      scrollBottomTimer = undefined;
    }
  }

  async function scrollChatToBottomAfterRender(): Promise<void> {
    await nextTick();
    await messageListRef.value?.scrollToBottom();
    if (typeof window !== "undefined") {
      clearScrollBottomRetry();
      scrollBottomFrame = window.requestAnimationFrame(() => {
        scrollBottomFrame = undefined;
        void messageListRef.value?.scrollToBottom();
      });
      scrollBottomTimer = window.setTimeout(() => {
        scrollBottomTimer = undefined;
        void messageListRef.value?.scrollToBottom();
      }, 320);
    }
  }

  function handleTimelineAtBottomChange(atBottom: boolean): void {
    sdk.setActiveTimelineAtBottom(atBottom);
  }

  function clearPeerPresenceRefreshTimer(): void {
    if (peerPresenceRefreshTimer === undefined) return;
    window.clearTimeout(peerPresenceRefreshTimer);
    peerPresenceRefreshTimer = undefined;
  }

  function schedulePeerPresenceRefresh(conversationId: string, peerUserId: string): void {
    clearPeerPresenceRefreshTimer();
    peerPresenceRefreshTimer = window.setTimeout(() => {
      peerPresenceRefreshTimer = undefined;
      if (sdk.activeConversationId.value !== conversationId) return;
      void sdk.refreshActivePeerPresence(peerUserId).then((status) => {
        if (sdk.activeConversationId.value === conversationId) {
          peerPresenceStatus.value = mapPresenceStatus(status);
        }
      });
    }, PEER_PRESENCE_REFRESH_DELAY_MS);
  }

  watch(
    () => sdk.activeConversationId.value,
    async (conversationId, previousConversationId) => {
      clearPeerPresenceRefreshTimer();
      if (previousConversationId) {
        await flushComposerDraftNow(previousConversationId, editingMessageId.value ? "" : composerText.value);
      } else {
        cancelScheduledDraft();
      }
      if (!conversationId) {
        setComposerTextSilently("");
        replyMessageId.value = "";
        editingMessageId.value = "";
        composerPanel.value = null;
        peerPresenceStatus.value = "offline";
        chatContentTab.value = "messages";
        exitMultiSelect();
        return;
      }
      const draft =
        sdk.conversations.value.find((item) => item.conversationId === conversationId)?.draft ?? "";
      setComposerTextSilently(draft);
      replyMessageId.value = "";
      editingMessageId.value = "";
      composerPanel.value = null;
      chatContentTab.value = "messages";
      exitMultiSelect();
      const peerUserId = resolvePeerUserId();
      if (peerUserId) {
        peerPresenceStatus.value = mapPresenceStatus(sdk.peerPresence.value[peerUserId] ?? "offline");
      } else {
        peerPresenceStatus.value = "offline";
      }
      await sdk.enterActiveConversation("chat_enter");
      await scrollChatToBottomAfterRender();
      if (peerUserId) {
        schedulePeerPresenceRefresh(conversationId, peerUserId);
      }
    },
    { immediate: true },
  );

  watch(pinnedCount, (count) => {
    if (count === 0 && chatContentTab.value === "pin") {
      chatContentTab.value = "messages";
    }
  });

  watch(
    () =>
      sdk.messages.value
        .map((row) => [
          row.timelineKey,
          row.serverId,
          row.clientMsgId,
          row.content?.contentType,
        ].join(":"))
        .join("|"),
    () => {
      void refreshVisibleMediaDownloadStates();
    },
    { flush: "post" },
  );

  watch(
    () => sdk.peerPresence.value,
    (presence) => {
      const peerUserId = resolvePeerUserId();
      if (!peerUserId) return;
      const status = presence[peerUserId];
      if (status) {
        peerPresenceStatus.value = mapPresenceStatus(status);
      }
    },
    { deep: true },
  );

  let locationGeneration = 0;
  function cancelMessageLocation() { locationGeneration += 1; }
  watch([sdk.activeConversationId, sdk.currentUserId], cancelMessageLocation, { flush: 'sync' });
  onBeforeUnmount(cancelMessageLocation);
  onBeforeRouteLeave(cancelMessageLocation);

  async function locateMessage(messageId: string): Promise<void> {
    const targetId = messageId.trim();
    const conversationId = sdk.activeConversationId.value;
    if (!targetId || !conversationId) return;
    const own = ++locationGeneration;
    const isCurrent = () => own === locationGeneration && conversationId === sdk.activeConversationId.value;
    chatContentTab.value = "messages";
    try {
      const result = await locateTimelineMessage({
        isCurrent,
        scroll: async () => {
          await nextTick();
          if (!isCurrent()) return false;
          return (await messageListRef.value?.scrollToMessage(targetId, true)) ?? false;
        },
        hasOlder: () => sdk.messageHasMore.value,
        loadOlder: () => sdk.loadOlderMessages(),
        maxLoads: MESSAGE_LOCATE_MAX_OLDER_LOADS,
      });
      if (result === 'missing' && isCurrent()) message.warning(t("chat.messageLocateFailed"));
    } catch (error) {
      if (isCurrent()) message.error(describeSdkError(error) || t("toast.loadHistoryFailed"));
    }
  }

  watch(() => workbenchUi.messageLocation?.value, (target) => {
    if (!target || target.conversationId !== sdk.activeConversationId.value) return;
    if (workbenchUi.messageLocation) workbenchUi.messageLocation.value = null;
    void locateMessage(target.messageId);
  }, { immediate: true, flush: 'post' });

  async function syncEmptyChat(): Promise<void> {
    try {
      await sdk.syncActiveConversation();
      await messageListRef.value?.scrollToBottom();
    } catch (error) {
      const detail = describeSdkError(error);
      message.error(detail || t("sync.failedTitle"));
    }
  }

  async function loadOlderMessages(): Promise<void> {
    try {
      await sdk.loadOlderMessages();
    } catch (error) {
      const detail = describeSdkError(error);
      message.error(detail || t("toast.loadHistoryFailed"));
    }
  }

  async function focusPinnedMessage(messageId: string): Promise<void> {
    await locateMessage(messageId);
  }

  return {
    clearScrollBottomRetry,
    clearPeerPresenceRefreshTimer,
    handleTimelineAtBottomChange,
    locateMessage,
    syncEmptyChat,
    loadOlderMessages,
    focusPinnedMessage,
  };
}
