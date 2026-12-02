import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch, type Ref } from "vue";
import { onBeforeRouteLeave } from "vue-router";
import type { FlareMessageList } from "@flare-im/vue-ui/components";
import { formatEmojiPackToken, getMessageText } from "@flare-im/vue-ui/utils";
import { describeSdkError } from "../../shared/errors/describeSdkError";
import type { FlareSdkContext } from "../sdk/flareSdkContext";
import { DraftIdleScheduler } from "../shared/draftIdleScheduler";
import { useFlareI18n } from "../shared/i18n";
import type { useFlareUpdates } from "../state/update";
import { useToast } from "../ui/toast";
import { createComposerAttachActions } from "./composerActionPresentation";
import type { createMessageOperationAdapter } from "./messageOperations";
import { composerActions, resolveComposerAction } from "./messageTypeRegistry";
import { useChatComposerMedia } from "./useChatComposerMedia";
import { useChatComposerSend } from "./useChatComposerSend";
import type { useMessageInteractionState } from "./useMessageInteractionState";

const DRAFT_IDLE_DELAY_MS = 5_000;

export function useChatComposer(input: {
  sdk: FlareSdkContext;
  updates: ReturnType<typeof useFlareUpdates>;
  interactions: ReturnType<typeof useMessageInteractionState>;
  operations: ReturnType<typeof createMessageOperationAdapter>;
  messageListRef: Ref<InstanceType<typeof FlareMessageList> | null>;
  activeTitle: Readonly<Ref<string>>;
  isConnected: Readonly<Ref<boolean>>;
}) {
  const { sdk, updates, interactions, operations, messageListRef, activeTitle, isConnected } = input;
  const { t } = useFlareI18n();
  const message = useToast();
  const { composerActionOpen, activeComposerOp } = interactions;

  const composerAttachActions = computed(() => createComposerAttachActions(composerActions, t));

  const composerText = ref("");
  const replyMessageId = ref("");
  const editingMessageId = ref("");
  const composerPanel = ref<"emoji" | "sticker" | "more" | null>(null);
  const composerRichMode = ref(false);

  const sending = ref(false);
  const composerStackRef = ref<HTMLElement | null>(null);
  const composerRef = ref<{
    insertAtCursor?: (text: string) => void;
    focus?: () => void;
    resetInput?: (value?: string) => void;
  } | null>(null);
  const composerSurfaceKey = ref(0);

  let typingTimer: number | undefined;
  let composerVoiceDomTarget: HTMLElement | null = null;
  let skipNextComposerTextWatch = false;
  let composerUserEditVersion = 0;

  const draftScheduler = new DraftIdleScheduler(DRAFT_IDLE_DELAY_MS, (conversationId, draft) =>
    sdk.clearConversationDraft(conversationId, draft),
  );

  const mediaPanelOpen = computed(() => composerPanel.value === "emoji" || composerPanel.value === "sticker");
  const composerMediaTab = computed<"emoji" | "sticker">(() =>
    composerPanel.value === "sticker" ? "sticker" : "emoji",
  );
  const canSendText = computed(() =>
    composerText.value.trim().length > 0
    && !sending.value
    && Boolean(sdk.activeConversationId.value),
  );

  const composerDisabled = computed(() => !sdk.activeConversationId.value);

  const composerPlaceholder = computed(() => (
    updates.readOnly.value ? t("composer.readOnlyUpdate") : t("chat.composerPlaceholder", { name: activeTitle.value })
  ));
  // A forced web update only reloads a page with nothing in the composer.
  watch(composerText, (text) => {
    updates.composerHasText.value = text.trim().length > 0;
  });

  const replyMessage = computed(() => findMessage(replyMessageId.value));
  const editingMessage = computed(() => findMessage(editingMessageId.value));
  const editingPreview = computed(() => (editingMessage.value ? getMessageText(editingMessage.value) : ""));

  const scrollToBottom = () => messageListRef.value?.scrollToBottom();

  const {
    cancelAllPendingDraftClears,
    scheduleComposerDraft,
    flushComposerDraftNow,
    clearComposerDraft,
    prepareComposerSend,
    withComposerSendDeadline,
    sendText,
    sendComposerPayload,
    resendMessage,
  } = useChatComposerSend({
    sdk, operations, draftScheduler, composerText, replyMessageId, editingMessageId, composerPanel,
    composerRichMode, sending, composerActionOpen, activeComposerOp, getEditVersion: () => composerUserEditVersion,
    replyMessage, scrollToBottom, setComposerTextSilently,
  });

  const {
    activeMediaAction,
    mediaPreviewOpen,
    mediaPreviewItems,
    isMediaComposerAction,
    closeMediaPreview,
    removeMediaPreviewItem,
    openMediaComposer,
    handleDroppedFiles,
    sendMediaPreview,
    sendVoiceRecording,
    handleComposerVoicePayload,
    handleComposerVoiceDomEvent,
  } = useChatComposerMedia({
    sdk, interactions, operations, composerPanel, sending, scrollToBottom, setComposerTextSilently, clearComposerDraft,
    prepareComposerSend, withComposerSendDeadline, sendComposerPayload,
  });

  watch(composerText, (draft) => {
    if (skipNextComposerTextWatch) {
      skipNextComposerTextWatch = false;
      return;
    }
    composerUserEditVersion += 1;
    if (editingMessageId.value) return;
    scheduleComposerDraft(draft);
    if (!isConnected.value) return;
    if (typingTimer !== undefined) {
      window.clearTimeout(typingTimer);
      typingTimer = undefined;
    }
    void sdk.sendTyping(true);
    typingTimer = window.setTimeout(() => {
      typingTimer = undefined;
      void sdk.sendTyping(false);
    }, 1200);
  });

  function findMessage(id: string) {
    if (!id) return null;
    return sdk.messages.value.find((m) => m.serverId === id || m.clientMsgId === id) ?? null;
  }

  function setComposerTextSilently(value: string): void {
    if (composerText.value === value) {
      composerRef.value?.resetInput?.(value);
      if (!value) composerSurfaceKey.value += 1;
      return;
    }
    skipNextComposerTextWatch = true;
    composerText.value = value;
    composerRef.value?.resetInput?.(value);
    if (!value) composerSurfaceKey.value += 1;
  }

  async function buildFromAction(op: string): Promise<void> {
    if (!sdk.activeConversationId.value) {
      message.warning(t("error.selectConversationFirst"));
      return;
    }
    const action = resolveComposerAction(op);
    if (action?.kind === "richText") {
      composerRichMode.value = true;
      composerPanel.value = null;
      await nextTick();
      return;
    }
    if (isMediaComposerAction(action)) {
      await openMediaComposer(action);
      return;
    }
    if (action) {
      interactions.openComposerAction(op);
      return;
    }
    if (sending.value) return;
    prepareComposerSend();
    sending.value = true;
    try {
      // 同其它发送路径：提交后立刻放行输入区，不等 ack。
      void withComposerSendDeadline(sdk.buildFromComposerAction(op, composerText.value))
        .catch((error: unknown) => {
          const detail = describeSdkError(error);
          message.error(detail || t("toast.sendFailed"));
        });
      setComposerTextSilently("");
      clearComposerDraft(undefined, true);
      composerPanel.value = null;
      await messageListRef.value?.scrollToBottom();
    } catch (error) {
      const detail = describeSdkError(error);
      message.error(detail || t("toast.sendFailed"));
    } finally {
      sending.value = false;
    }
  }

  function insertEmojiPackKey(packKey: string): void {
    const token = formatEmojiPackToken(packKey);
    if (!token) return;
    if (composerRef.value?.insertAtCursor) {
      composerRef.value.insertAtCursor(token);
      return;
    }
    composerText.value = `${composerText.value}${token}`;
  }

  type ComposerStickerSendPick = {
    stickerId: string;
    packageId: string;
    url: string;
  };

  function onSendStickerFromPanel(payload: { picks: ComposerStickerSendPick[] }): void {
    const pick = payload.picks[0];
    if (!pick) return;
    void sendStickerItem(pick);
  }

  async function sendStickerItem(sticker: ComposerStickerSendPick): Promise<void> {
    if (!sdk.activeConversationId.value) {
      message.warning(t("error.selectConversationFirst"));
      return;
    }
    // 贴纸连点是常见操作，等 ack 会让第二次点击看起来没反应。
    void withComposerSendDeadline(sdk.sendSticker({
      stickerId: sticker.stickerId,
      packageId: sticker.packageId,
      url: sticker.url,
      stickerFormat: "webp",
    })).catch((error: unknown) => {
      const detail = describeSdkError(error);
      message.error(detail || t("toast.stickerSendFailed"));
    });
    await messageListRef.value?.scrollToBottom();
  }

  function dismissMediaPanel(): void {
    if (composerPanel.value === "emoji" || composerPanel.value === "sticker") {
      composerPanel.value = null;
    }
  }

  function onChatEscape(event: KeyboardEvent): void {
    if (event.key !== "Escape") return;
    dismissMediaPanel();
  }

  function syncComposerVoiceDomListener(): void {
    const nextTarget = composerStackRef.value;
    if (composerVoiceDomTarget === nextTarget) return;
    composerVoiceDomTarget?.removeEventListener("flare-send-voice", handleComposerVoiceDomEvent as EventListener);
    composerVoiceDomTarget = nextTarget;
    composerVoiceDomTarget?.addEventListener("flare-send-voice", handleComposerVoiceDomEvent as EventListener);
  }

  onMounted(() => {
    window.addEventListener("keydown", onChatEscape);
    window.addEventListener("flare-send-voice", handleComposerVoiceDomEvent as EventListener);
    void nextTick(() => {
      syncComposerVoiceDomListener();
    });
  });

  watch(composerStackRef, syncComposerVoiceDomListener, { flush: "post" });

  onBeforeUnmount(() => {
    window.removeEventListener("keydown", onChatEscape);
    window.removeEventListener("flare-send-voice", handleComposerVoiceDomEvent as EventListener);
    composerVoiceDomTarget?.removeEventListener("flare-send-voice", handleComposerVoiceDomEvent as EventListener);
    composerVoiceDomTarget = null;
    closeMediaPreview();
    if (typingTimer !== undefined) {
      window.clearTimeout(typingTimer);
      typingTimer = undefined;
    }
    cancelAllPendingDraftClears();
    void draftScheduler.flush();
    draftScheduler.dispose();
  });

  onBeforeRouteLeave(async () => {
    await flushComposerDraftNow(sdk.activeConversationId.value, editingMessageId.value ? "" : composerText.value);
  });

  function toggleComposerPanel(panel: "emoji" | "sticker" | "more" | null): void {
    composerPanel.value = panel;
    void messageListRef.value?.scrollToBottom();
  }

  function setComposerMediaTab(tab: "emoji" | "sticker"): void {
    composerPanel.value = tab;
    void messageListRef.value?.scrollToBottom();
  }

  return {
    composerAttachActions, composerDisabled, composerText, replyMessageId, editingMessageId, composerPanel,
    composerRichMode, sending, composerStackRef, composerRef, composerSurfaceKey, mediaPanelOpen, composerMediaTab,
    canSendText, composerPlaceholder, replyMessage, editingPreview, findMessage, setComposerTextSilently,
    flushComposerDraftNow, cancelScheduledDraft: () => draftScheduler.cancel(), sendText, sendComposerPayload,
    resendMessage, activeMediaAction, mediaPreviewOpen, mediaPreviewItems, closeMediaPreview, removeMediaPreviewItem,
    handleDroppedFiles, sendMediaPreview, sendVoiceRecording, handleComposerVoicePayload, buildFromAction,
    insertEmojiPackKey, onSendStickerFromPanel, dismissMediaPanel, toggleComposerPanel, setComposerMediaTab,
  };
}
