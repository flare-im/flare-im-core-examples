import { nextTick,type Ref } from "vue";
import { MessageContentType,type Message,type MessageContent } from "@flare-im/sdk/web";
import { getMessageText,isMarkdown,markdownToPlainText,resolveLoneEmojiPackKey } from "@flare-im/vue-ui/utils";
import type { DraftIdleScheduler } from "../shared/draftIdleScheduler";
import type { createMessageOperationAdapter } from "./messageOperations";
import type { ComposerPayloadRequest } from "./types";
import { resolveComposerAction } from "./messageTypeRegistry";
import { describeSdkError } from "../../shared/errors/describeSdkError";
import { useFlareI18n } from "../shared/i18n";
import { useToast } from "../ui/toast";
import type { FlareSdkContext } from "../sdk/flareSdkContext";

type MessageIdentity = Pick<Message, "serverId" | "clientMsgId" | "senderId" | "messageType" | "content">;

const DRAFT_CLEAR_DELAY_MS = 1_200;

export function useChatComposerSend({
  sdk, operations, draftScheduler, composerText, replyMessageId, editingMessageId, composerPanel,
  composerRichMode, sending, composerActionOpen, activeComposerOp, getEditVersion,
  replyMessage, scrollToBottom, setComposerTextSilently,
}: {
  sdk: FlareSdkContext;
  operations: ReturnType<typeof createMessageOperationAdapter>;
  draftScheduler: DraftIdleScheduler;
  composerText: Ref<string>;
  replyMessageId: Ref<string>;
  editingMessageId: Ref<string>;
  composerPanel: Ref<"emoji" | "sticker" | "more" | null>;
  composerRichMode: Ref<boolean>;
  sending: Ref<boolean>;
  composerActionOpen: Ref<boolean>;
  activeComposerOp: Ref<string>;
  getEditVersion: () => number;
  replyMessage: Readonly<Ref<FlareSdkContext["messages"]["value"][number] | null>>;
  scrollToBottom: () => void | Promise<void>;
  setComposerTextSilently: (text: string) => void;
}) {
  const { t } = useFlareI18n();
  const message = useToast();

  const draftClearTimers = new Map<string, number>();

  function messageId(message: MessageIdentity): string {
    return message.serverId || message.clientMsgId;
  }

  function quotedMessageContent(message: MessageIdentity): MessageContent {
    if (message.content) {
      return {
        contentType: message.content.contentType,
        data: message.content.data,
      };
    }
    return {
      contentType: MessageContentType.Text,
      data: {
        text: getMessageText(message),
        mentions: [],
      },
    };
  }

  function cancelPendingDraftClear(conversationId: string): void {
    const timer = draftClearTimers.get(conversationId);
    if (timer === undefined) return;
    window.clearTimeout(timer);
    draftClearTimers.delete(conversationId);
  }

  function cancelAllPendingDraftClears(): void {
    for (const timer of draftClearTimers.values()) {
      window.clearTimeout(timer);
    }
    draftClearTimers.clear();
  }

  function scheduleComposerDraft(draft: string): void {
    const conversationId = sdk.activeConversationId.value;
    if (conversationId && draft.trim()) {
      cancelPendingDraftClear(conversationId);
    }
    draftScheduler.schedule({
      conversationId,
      draft,
    });
  }

  async function flushComposerDraftNow(
    conversationId = sdk.activeConversationId.value,
    draft = composerText.value,
  ): Promise<void> {
    if (conversationId && draft.trim()) {
      cancelPendingDraftClear(conversationId);
    }
    await draftScheduler.flush({ conversationId, draft });
  }

  function clearComposerDraft(conversationId = sdk.activeConversationId.value, immediate = false): Promise<void> | void {
    draftScheduler.cancel();
    if (!conversationId) return;
    cancelPendingDraftClear(conversationId);
    if (immediate) {
      return sdk.clearConversationDraft(conversationId, "");
    }
    const timer = window.setTimeout(() => {
      draftClearTimers.delete(conversationId);
      void sdk.clearConversationDraft(conversationId, "");
    }, DRAFT_CLEAR_DELAY_MS);
    draftClearTimers.set(conversationId, timer);
  }

  function prepareComposerSend(): void {
    draftScheduler.cancel();
    const conversationId = sdk.activeConversationId.value;
    if (conversationId) cancelPendingDraftClear(conversationId);
  }

  async function withComposerSendDeadline<T>(task: Promise<T>): Promise<T> {
    // 不再对发送施加独立的超时死线：发送的权威终态归核心 reliable_queue（10s 单次 ack
    // 超时 + 3 次幂等重试 + 落库对账，窗口 ~40s；成功 SendAck / 失败 SendFailed 由核心直接
    // 更新消息 store，气泡经视图 delta 呈现、失败带重发入口）。这里曾有一条 35s 死线，比核心
    // 窗口短，会把 SendAck 下行帧偶发丢/迟、其实已投递的消息提前误报失败。改为透传。
    return await task;
  }

  function titleFromRichMarkdown(markdown: string): string {
    const firstLine = markdownToPlainText(markdown)
      .split(/\r?\n/)
      .map((line) => line.trim())
      .find(Boolean) ?? "";
    return (firstLine || t("composeType.richText.label")).slice(0, 48);
  }

  function buildRichTextPayload(markdown: string): ComposerPayloadRequest {
    const action = resolveComposerAction("create_rich_doc");
    if (!action) throw new Error(t("toast.richBuilderUnavailable"));
    return action.buildRequest({
      markdown,
      title: titleFromRichMarkdown(markdown),
    });
  }

  function textLooksLikeRichMarkdown(text: string): boolean {
    return isMarkdown(text);
  }

  async function sendText(submittedText?: string): Promise<void> {
    const text = (submittedText ?? composerText.value).trim();
    if (!text) {
      message.warning(t("toast.enterContent"));
      return;
    }
    if (!sdk.activeConversationId.value) {
      message.warning(t("error.selectConversationFirst"));
      return;
    }
    if (sending.value) return;

    prepareComposerSend();
    sending.value = true;
    let sendAcknowledged = false;
    const composerVersionAtSubmit = getEditVersion();
    try {
      setComposerTextSilently("");
      await clearComposerDraft(undefined, true);
      let task: Promise<void>;
      if (editingMessageId.value) {
        task = sdk.editMessageText(editingMessageId.value, text);
      } else if (replyMessage.value) {
        task = sdk.buildAndSendMessage("create_quote", {
          text,
          quotedMessageId: messageId(replyMessage.value),
          quotedSenderId: replyMessage.value.senderId,
          quotedTextPreview: getMessageText(replyMessage.value),
          quotedContent: quotedMessageContent(replyMessage.value),
        });
      } else if (composerRichMode.value || textLooksLikeRichMarkdown(text)) {
        task = operations.sendComposerPayload(buildRichTextPayload(text));
      } else {
        const loneEmojiKey = resolveLoneEmojiPackKey(text);
        if (loneEmojiKey) {
          task = sdk.sendEmoji(loneEmojiKey);
        } else {
          task = sdk.sendText(text);
        }
      }
      // 不等 ack 再放行输入框。
      //
      // 原来这里 `await` 整个发送直到服务端 ack，而 `sending` 守卫覆盖同一段时间
      // （`if (sending.value) return;`）。ack 迟到时——线上实测过 ack 根本没回来、
      // 一直到 30s 超时——这期间用户的每一次点击都被**静默丢弃**：
      // 没有气泡、没有提示、也没有进入核心，看起来就像“发送键坏了”。
      //
      // 发送本身已经是有状态的：核心在入队前就把消息以 sending 落库并发总线，
      // 失败会翻成 failed 并由气泡呈现重发入口。所以这里只负责“交出去”，
      // 后续状态一律由 ack / 回执事件驱动。
      void withComposerSendDeadline(task).catch((error: unknown) => {
        const detail = describeSdkError(error);
        message.error(detail || t("toast.sendFailed"));
        // 仅当用户此后没有再输入时，才把原文放回输入框，避免覆盖新内容
        if (getEditVersion() === composerVersionAtSubmit && !composerText.value.trim()) {
          setComposerTextSilently(text);
          void flushComposerDraftNow(sdk.activeConversationId.value, text);
        }
      });
      sendAcknowledged = true;
      editingMessageId.value = "";
      replyMessageId.value = "";
      composerPanel.value = null;
      await nextTick();
      await scrollToBottom();
    } catch (error) {
      // 这里只剩**提交前**的同步失败（构建载荷、清草稿）
      const detail = describeSdkError(error);
      if (sendAcknowledged) {
        console.warn("[flare-web] post_send_cleanup_failed", detail);
        return;
      }
      message.error(detail || t("toast.sendFailed"));
      if (!composerText.value.trim()) {
        setComposerTextSilently(text);
        void flushComposerDraftNow(sdk.activeConversationId.value, text);
      }
    } finally {
      sending.value = false;
    }
  }

  async function sendComposerPayload(
    payload: ComposerPayloadRequest,
    options: { rethrow?: boolean } = {},
  ): Promise<void> {
    if (sending.value) return;
    prepareComposerSend();
    sending.value = true;
    try {
      // 同文本/语音路径：不等 ack 再放行。媒体还要先上传，等下去锁住输入区更久，
      // 期间的点击会被 `sending` 守卫静默丢弃（没有气泡、没有提示）。
      const task = withComposerSendDeadline(operations.sendComposerPayload(payload))
        .catch((error: unknown) => {
          const detail = describeSdkError(error);
          message.error(detail || t("toast.sendFailed"));
          if (options.rethrow) throw error;
        });
      composerActionOpen.value = false;
      activeComposerOp.value = "";
      setComposerTextSilently("");
      clearComposerDraft(undefined, true);
      composerPanel.value = null;
      await scrollToBottom();
      // rethrow 由调用方决定是否等待失败结果；默认不阻塞输入区
      if (options.rethrow) await task;
    } catch (error) {
      const detail = describeSdkError(error);
      message.error(detail || t("toast.sendFailed"));
      if (options.rethrow) throw error;
    } finally {
      sending.value = false;
    }
  }

  async function resendMessage(clientMsgId: string): Promise<void> {
    if (!clientMsgId || sending.value) return;
    sending.value = true;
    try {
      // 重发同样不等 ack：这条消息的状态本来就在气泡上（sending / failed），
      // 阻塞输入区只会让用户在等待期间点什么都没反应。
      void withComposerSendDeadline(sdk.resendFailedMessage(clientMsgId))
        .catch((error: unknown) => {
          const detail = describeSdkError(error);
          message.error(detail || t("toast.resendFailed"));
        });
      await scrollToBottom();
    } finally {
      sending.value = false;
    }
  }

  return {
    cancelAllPendingDraftClears,
    scheduleComposerDraft,
    flushComposerDraftNow,
    clearComposerDraft,
    prepareComposerSend,
    withComposerSendDeadline,
    sendText,
    sendComposerPayload,
    resendMessage,
  };
}
