import { computed,type Ref } from "vue";
import { getMessageText } from "@flare-im/vue-ui/utils";
import type { FlareIconName } from "@flare-im/vue-ui/components";
import type { FlareConversationHeaderAction,MessageBatchAction } from "@flare-im/vue-ui/contracts";
import { useFlareWorkbenchUi } from "../../composables/useFlareWorkbenchUi";
import type { createMessageOperationAdapter } from "./messageOperations";
import type { useMessageInteractionState } from "./useMessageInteractionState";
import type { BatchOperationResult,ForwardMode,MessagePinScope } from "./types";
import { describeSdkError } from "../../shared/errors/describeSdkError";
import { useFlareI18n } from "../shared/i18n";
import { useToast } from "../ui/toast";
import type { FlareSdkContext } from "../sdk/flareSdkContext";

export function useChatMessageActions({
  sdk, interactions, operations, replyMessageId, editingMessageId, composerPanel, chatContentTab,
  operationBusy, findMessage, setComposerTextSilently, updateBadge,
}: {
  sdk: Pick<FlareSdkContext, "recallMessageById" | "refreshActiveChat" | "runDispatch" | "sdkLab">;
  interactions: ReturnType<typeof useMessageInteractionState>;
  operations: ReturnType<typeof createMessageOperationAdapter>;
  replyMessageId: Ref<string>;
  editingMessageId: Ref<string>;
  composerPanel: Ref<"emoji" | "sticker" | "more" | null>;
  chatContentTab: Ref<"messages" | "pin">;
  operationBusy: Readonly<Ref<boolean>>;
  updateBadge: Readonly<Ref<boolean>>;
  findMessage: (id: string) => FlareSdkContext["messages"]["value"][number] | null;
  setComposerTextSilently: (text: string) => void;
}) {
  const { t } = useFlareI18n();
  const message = useToast();

  const workbenchUi = useFlareWorkbenchUi();
  const { multiSelectMode, selectedMessageIds, allSelected, forwardMode } = interactions;

  async function reactMessage(id: string, emoji: string): Promise<void> {
    try {
      await operations.toggleReaction(id, emoji);
    } catch (error) {
      const detail = describeSdkError(error);
      message.error(detail || t("toast.reactFailed"));
    }
  }

  function forwardOne(id: string): void {
    selectedMessageIds.value = [id];
    interactions.openForward("separate", [id]);
  }

  async function recallMessage(id: string): Promise<void> {
    try {
      await sdk.recallMessageById(id);
      if (editingMessageId.value === id) cancelEditingMessage();
    } catch (error) {
      const detail = describeSdkError(error);
      message.error(detail || t("toast.recallFailed"));
    }
  }

  function editMessage(id: string): void {
    const target = findMessage(id);
    if (!target) {
      message.warning(t("toast.editNotFound"));
      return;
    }
    const text = getMessageText(target).trim();
    if (!text) {
      message.warning(t("toast.editNoText"));
      return;
    }
    editingMessageId.value = id;
    replyMessageId.value = "";
    composerPanel.value = null;
    setComposerTextSilently(text);
  }

  function cancelEditingMessage(): void {
    editingMessageId.value = "";
    setComposerTextSilently("");
  }

  async function markMessage(id: string): Promise<void> {
    sdk.sdkLab.messageId = id;
    await sdk.runDispatch("mark_by_message_id");
    await sdk.refreshActiveChat();
  }

  async function deleteMessage(id: string): Promise<void> {
    const result = await operations.deleteMessagesForSelf([id]);
    showBatchResult(t("toast.batchAction.delete"), result);
  }

  async function pinMessage(id: string, pinned: boolean, scope: MessagePinScope = "conversation"): Promise<void> {
    const result = await operations.setMessagesPinned([id], pinned, scope);
    showBatchResult(pinned ? t("toast.batchAction.pin") : t("toast.batchAction.unpin"), result);
  }

  function startReply(id: string): void {
    editingMessageId.value = "";
    replyMessageId.value = id;
    composerPanel.value = null;
  }

  function startMultiSelect(id: string): void {
    cancelEditingMessage();
    replyMessageId.value = "";
    composerPanel.value = null;
    chatContentTab.value = "messages";
    interactions.enterMultiSelect(id);
  }

  function toggleSelected(id: string): void {
    interactions.toggleSelected(id);
  }

  function exitMultiSelect(): void {
    interactions.exitMultiSelect();
  }

  function forwardSelected(merge: boolean): void {
    if (!selectedMessageIds.value.length) return;
    interactions.openForward(merge ? "merged" : "separate");
  }

  async function deleteSelectedForSelf(): Promise<void> {
    const result = await operations.deleteMessagesForSelf(selectedMessageIds.value);
    showBatchResult(t("toast.batchAction.delete"), result);
    if (!result.failed.length) exitMultiSelect();
  }

  async function pinSelected(): Promise<void> {
    const result = await operations.setMessagesPinned(selectedMessageIds.value, true, "conversation");
    showBatchResult(t("toast.batchAction.pin"), result);
    if (!result.failed.length) exitMultiSelect();
  }

  async function pinSelectedForSelf(): Promise<void> {
    const result = await operations.setMessagesPinned(selectedMessageIds.value, true, "self");
    showBatchResult(t("toast.batchAction.pinSelf"), result);
    if (!result.failed.length) exitMultiSelect();
  }

  function handleBatchAction(payload: { action: MessageBatchAction; ids: string[] }): void {
    switch (payload.action) {
      case "forwardEach": forwardSelected(false); break;
      case "forwardMerged": forwardSelected(true); break;
      case "pin": void pinSelected(); break;
      case "pinSelf": void pinSelectedForSelf(); break;
      case "delete": void deleteSelectedForSelf(); break;
    }
  }

  function showBatchResult(action: string, result: BatchOperationResult): void {
    if (result.failed.length) {
      message.error(t("toast.batchPartial", { action, ok: result.succeeded.length, total: result.total, fail: result.failed.length, detail: result.failed[0]?.reason ?? "" }));
      return;
    }
    message.success(t("toast.batchSuccess", { action, ok: result.succeeded.length, total: result.total }));
  }

  function openPreview(id: string): void {
    workbenchUi.openPreview(id);
  }

  async function confirmForward(payload: { targetConversationId: string; title: string }): Promise<void> {
    const mode: ForwardMode = forwardMode.value;
    const result = await operations.forwardMessages({
      mode,
      targetConversationId: payload.targetConversationId,
      title: payload.title,
      messageIds: selectedMessageIds.value,
    });
    showBatchResult(mode === "merged" ? t("toast.batchAction.forwardMerged") : t("toast.batchAction.forwardEach"), result);
    if (!result.failed.length) {
      interactions.closeForward();
      exitMultiSelect();
    }
  }

  const headerActions = computed<Array<FlareConversationHeaderAction & { icon: FlareIconName }>>(() => multiSelectMode.value ? [
    { id: 'selectAll', label: t('enhance.selectAll'), icon: 'check', enabled: !operationBusy.value && !allSelected.value },
    { id: 'forwardEach', label: t('enhance.forwardEach'), icon: 'share', enabled: selectedMessageIds.value.length > 0 },
    { id: 'forwardMerged', label: t('enhance.forwardMerged'), icon: 'share', enabled: selectedMessageIds.value.length > 1 },
    { id: 'pin', label: t('chat.pinTab'), icon: 'pin', enabled: selectedMessageIds.value.length > 0 },
    { id: 'pinSelf', label: t('toast.batchAction.pinSelf'), icon: 'pin', enabled: selectedMessageIds.value.length > 0 },
    { id: 'delete', label: t('enhance.opDelete'), icon: 'delete', enabled: selectedMessageIds.value.length > 0 },
  ] : [
    { id: 'search', label: t('workbench.searchMessages'), icon: 'search' },
    { id: 'sdkBuild', label: t('workbench.sdkMsgType'), icon: 'file' },
    { id: 'more', label: t('workbench.more'), icon: 'more', dot: updateBadge.value },
  ]);

  function handleHeaderAction(action: { id: string }): void {
    switch (action.id) {
      case 'search': workbenchUi.openChatSearch(); break;
      case 'sdkBuild': workbenchUi.openSdkBuild(); break;
      case 'more': workbenchUi.openMore(); break;
      case 'selectAll': interactions.selectAll(); break;
      case 'forwardEach': forwardSelected(false); break;
      case 'forwardMerged': forwardSelected(true); break;
      case 'pin': void pinSelected(); break;
      case 'pinSelf': void pinSelectedForSelf(); break;
      case 'delete': void deleteSelectedForSelf(); break;
    }
  }

  return {
    reactMessage,
    forwardOne,
    recallMessage,
    editMessage,
    cancelEditingMessage,
    markMessage,
    deleteMessage,
    pinMessage,
    startReply,
    startMultiSelect,
    toggleSelected,
    exitMultiSelect,
    handleBatchAction,
    openPreview,
    confirmForward,
    headerActions,
    handleHeaderAction,
  };
}
