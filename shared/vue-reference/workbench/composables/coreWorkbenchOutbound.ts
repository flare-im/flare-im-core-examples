import { validSearchTimeRange,type FlareSearchTimeRange } from "@flare-im/vue-ui/contracts";
import { watch } from "vue";
import type { Ref,ComputedRef } from "vue";
import { translateFlare } from "@flare-im/vue-ui/i18n";
import type {
  Conversation,FlareImClient,Message,MessageSendCallback,
  MessageSearchKind,SendMessageResponse
} from "@flare-im/sdk/web";

import type { ConnectionPhase } from "@flare-im/sdk/web";
import {
  type BuildAndSendMessageRequest,
  type LoginFormState,
  type SdkLabState,
  parseJsonParams,
} from "./coreClientSupport";

export function createCoreWorkbenchOutbound({
  client,
  form,
  sdkLab,
  connectionPhase,
  currentUserId,
  activeConversationId,
  conversations,
  messages,
  messageSearchResults,
  activeConversation,
  messageMatchesId,
  sendMessageUntilSettled,
  buildTypedMessage,
  searchMessages,
  log,
  refreshDerivedState,
  removeMessageById,
  patchLocalReaction,
  errorMessage,
  isDatabaseLockedError,
  isTimeoutError,
  wait,
  outgoingActivity,
}: {
  client: FlareImClient;
  form: LoginFormState;
  sdkLab: SdkLabState;
  connectionPhase: ComputedRef<ConnectionPhase | "idle">;
  currentUserId: Ref<string, string>;
  activeConversationId: Ref<string, string>;
  conversations: Ref<Conversation[]>;
  messages: Ref<Message[]>;
  messageSearchResults: Ref<Message[]>;
  activeConversation: Ref<Conversation | undefined, Conversation | undefined>;
  messageMatchesId: (message: Message, id: string) => boolean;
  sendMessageUntilSettled: (message: Message, callback?: MessageSendCallback) => Promise<void>;
  buildTypedMessage: (request: BuildAndSendMessageRequest) => Promise<Message>;
  searchMessages: (request: { conversationId?: string; keyword: string; kinds?: readonly MessageSearchKind[]; limit?: number; includeRecalled?: boolean; fromTime?: number; toTime?: number; }) => Promise<readonly Message[]>;
  log: (label: string, detail?: string) => void;
  refreshDerivedState: () => void;
  removeMessageById: (messageId: string) => void;
  patchLocalReaction: (messageId: string, emoji: string, userId: string, action: number) => void;
  errorMessage: (error: unknown) => string;
  isDatabaseLockedError: (error: unknown) => boolean;
  isTimeoutError: (error: unknown) => boolean;
  wait: (ms: number) => Promise<void>;
  outgoingActivity: { lastSendAt: number; activeSends: number };
}) {
  let activeSearchGeneration = 0;
  function invalidateActiveSearch(): void {
    activeSearchGeneration += 1;
    messageSearchResults.value = [];
  }
  watch([activeConversationId, currentUserId], invalidateActiveSearch, { flush: 'sync' });
  function localStateForMessage(
    message: Message,
    patch: Partial<NonNullable<Message["localState"]>>,
  ): NonNullable<Message["localState"]> {
    return {
      failed: false,
      isLocal: false,
      pendingUploads: [],
      sending: false,
      sortTs: message.localState?.sortTs ?? message.clientCreatedAt ?? Date.now(),
      uploadProgress: 0,
      uploading: false,
      ...message.localState,
      ...patch,
    };
  }

  function patchMessageByClientId(
    clientMsgId: string,
    update: (message: Message) => Message,
  ): boolean {
    const id = clientMsgId.trim();
    if (!id) return false;
    let changed = false;
    messages.value = messages.value.map((item) => {
      if (item.clientMsgId !== id) return item;
      changed = true;
      return update(item);
    });
    return changed;
  }

  function localTimelineSortTs(message: Message): number {
    return message.timelineSortTs || message.clientCreatedAt || message.createdAt || Date.now();
  }

  function outgoingTimelineKey(message: Message): string {
    return message.timelineKey.trim()
      || (message.clientMsgId ? `client:${message.clientMsgId}` : "")
      || message.serverId.trim();
  }

  function patchConversationLastOutgoing(message: Message): void {
    const conversationId = message.conversationId.trim();
    if (!conversationId) return;
    const preview = message.textPreview.trim();
    const at = localTimelineSortTs(message);
    const lastMessageId = message.serverId.trim() || message.clientMsgId.trim();
    let changed = false;
    const patch = (item: Conversation): Conversation => {
      if (item.conversationId !== conversationId) return item;
      changed = true;
      return {
        ...item,
        draft: "",
        lastMessageAt: at,
        lastMessageId: lastMessageId || item.lastMessageId,
        lastMessagePreview: preview || item.lastMessagePreview,
        lastSenderId: message.senderId || currentUserId.value || item.lastSenderId,
        lastSenderNickname: message.senderDisplayName || message.senderName || item.lastSenderNickname,
        updatedAt: Math.max(Number(item.updatedAt) || 0, at),
        updatedAtTs: Math.max(Number(item.updatedAtTs ?? item.updatedAt) || 0, at),
      };
    };
    conversations.value = conversations.value.map(patch);
    if (activeConversation.value?.conversationId === conversationId) {
      activeConversation.value = patch(activeConversation.value);
    }
    if (changed) {
      refreshDerivedState();
    }
  }

  function upsertOutgoingMessageInActiveTimeline(
    message: Message,
    localStatePatch: Partial<NonNullable<Message["localState"]>>,
  ): void {
    const conversationId = message.conversationId.trim();
    if (!conversationId || conversationId !== activeConversationId.value.trim()) return;
    const timelineKey = outgoingTimelineKey(message);
    const timelineSortTs = localTimelineSortTs(message);
    const nextMessage: Message = {
      ...message,
      timelineKey,
      timelineSortTs,
      createdAt: message.createdAt || timelineSortTs,
      updatedAt: message.updatedAt || timelineSortTs,
      status: message.status > 0 ? message.status : 1,
      localState: localStateForMessage(
        { ...message, timelineKey, timelineSortTs },
        localStatePatch,
      ),
    };
    const clientMsgId = nextMessage.clientMsgId.trim();
    const serverId = nextMessage.serverId.trim();
    const existingIndex = messages.value.findIndex((item) =>
      (clientMsgId && item.clientMsgId === clientMsgId)
      || (timelineKey && item.timelineKey === timelineKey)
      || (serverId && item.serverId === serverId),
    );
    if (existingIndex >= 0) {
      const next = [...messages.value];
      next[existingIndex] = {
        ...next[existingIndex],
        ...nextMessage,
        localState: localStateForMessage(nextMessage, localStatePatch),
      };
      messages.value = next;
    } else {
      messages.value = [...messages.value, nextMessage];
    }
    patchConversationLastOutgoing(nextMessage);
  }

  function markMessageSending(message: Message): void {
    upsertOutgoingMessageInActiveTimeline(message, {
      failed: false,
      isLocal: true,
      sending: true,
      // 不要在这里写死 uploading: false。
      //
      // 带本地媒体的消息由**核心**置为 uploading 并按字节回填 upload_progress
      // （send_with_media 在上传前就落库并发总线）。这里一刀切成 false 会把核心的
      // 上传态盖掉，气泡上的进度覆盖层就永远不显示——线上实测 8MB 图片上传约 1.2s，
      // 核心存储里确实是 uploading:true，而 UI 全程 uploading:0。
      //
      // 保留消息自身的上传态：纯文本本来就没有，媒体则跟随核心。
      uploading: message.localState?.uploading ?? false,
      uploadProgress: message.localState?.uploadProgress ?? 0,
    });
  }

  function markMessageSent(message: Message, ack: SendMessageResponse): void {
    patchMessageByClientId(ack.clientMsgId || message.clientMsgId, (item) => ({
      ...item,
      serverId: ack.serverId || item.serverId,
      conversationSeq: ack.seq > 0 ? ack.seq : item.conversationSeq,
      updatedAt: ack.timestamp > 0 ? ack.timestamp : item.updatedAt,
      status: Math.max(item.status, 2),
      localState: localStateForMessage(item, {
        failed: false,
        isLocal: true,
        sending: false,
        uploading: false,
        uploadProgress: 100,
      }),
    }));
  }

  function markMessageFailed(message: Message): void {
    patchMessageByClientId(message.clientMsgId, (item) => ({
      ...item,
      localState: localStateForMessage(item, {
        failed: true,
        isLocal: true,
        sending: false,
        uploading: false,
      }),
    }));
  }

  async function sendBuiltMessage(message: Message, callback?: MessageSendCallback): Promise<void> {
    markMessageSending(message);
    outgoingActivity.activeSends += 1;
    outgoingActivity.lastSendAt = Date.now();
    try {
      await sendMessageUntilSettled(message, {
        onSuccess: ({ ack }) => {
          markMessageSent(message, ack);
          log("send_ack", `${ack.conversationId}#${ack.seq}`);
          callback?.onSuccess?.({ ack });
        },
        onFailure: (failure) => {
          markMessageFailed(message);
          log("send_failed", failure.reason);
          callback?.onFailure?.(failure);
        },
      });
    } finally {
      outgoingActivity.activeSends = Math.max(0, outgoingActivity.activeSends - 1);
      outgoingActivity.lastSendAt = Date.now();
    }
  }

  function conversationMentionUserIds(conversation: Conversation | null | undefined): string[] {
    if (!conversation) return [];
    const currentUserId = form.userId.trim();
    const ids = new Set<string>();
    const add = (value: unknown): void => {
      if (typeof value !== "string") return;
      const id = value.trim();
      if (!id || id === currentUserId) return;
      ids.add(id);
    };
    for (const participant of conversation.participants ?? []) add(participant.userId);
    for (const participant of conversation.memberPreview ?? []) add(participant.userId);
    const channel = conversation.channelId?.trim() ?? "";
    if (channel.startsWith("users:")) {
      for (const item of channel.slice("users:".length).split(/[,\s，、;；|]+/)) add(item);
    }
    return [...ids];
  }


  async function sendText(text: string, mentionUsers: readonly string[] = []): Promise<void> {
    if (!activeConversationId.value) {
      throw new Error(translateFlare("error.openConversationBeforeSend"));
    }
    const conversationId = activeConversationId.value;
    try {
      // 提及由**核心**从正文解析（`@全员` / `@所有人` / `@all` / `@某人`，含中文显示名）。
      // 这里只把用户显式选中的人透传过去，与核心的解析结果取并集。
      // 曾经在这一层用 `/(^|\s)@all(\s|$)/i` 判定 @全员：中文打 `@全员` 不生效，
      // 而其余四端根本不解析 —— 同样的文字在不同端产生不同的消息。
      const draft = await client.messageBuilder.buildText({
        conversationId,
        text,
        mentionUsers: [...mentionUsers],
        mentionAll: false,
      });
      await sendBuiltMessage(draft);
      void clearConversationDraft(conversationId).catch((error) => {
        log("draft_clear_failed", errorMessage(error));
      });
    } catch (error) {
      log("send_failed", errorMessage(error));
      throw error;
    }
  }

  async function sendTypedMessage(request: Omit<BuildAndSendMessageRequest, "conversationId"> & { conversationId?: string }): Promise<void> {
    const conversationId = request.conversationId ?? activeConversationId.value;
    if (!conversationId) return;
    const draft = await buildTypedMessage({
      conversationId,
      op: request.op,
      params: request.params ?? {},
      callback: request.callback,
    });
    await sendBuiltMessage(draft, request.callback);
    log("send_message", draft.clientMsgId || draft.serverId || conversationId);
  }

  async function buildAndSendMessage(op = sdkLab.buildOp, overrides: Record<string, unknown> = {}): Promise<void> {
    if (!activeConversationId.value) {
      throw new Error(translateFlare("error.openConversationBeforeSend"));
    }
    const conversationId = activeConversationId.value;
    const params = {
      text: sdkLab.messageText,
      emoji: sdkLab.messageText || sdkLab.reaction,
      ...parseJsonParams(sdkLab.jsonParams),
      ...overrides,
    };
    try {
      const draft = await buildTypedMessage({
        op,
        conversationId,
        params,
      });
      await sendBuiltMessage(draft);
      void clearConversationDraft(conversationId).catch((error) => {
        log("draft_clear_failed", errorMessage(error));
      });
      log("send_message", draft.clientMsgId || draft.serverId || conversationId);
    } catch (error) {
      throw error;
    }
  }

  async function buildFromComposerAction(op: string, composerText = ""): Promise<void> {
    if (op === "create_text") {
      await sendText(composerText || sdkLab.messageText);
      return;
    }
    await buildAndSendMessage(op, { text: composerText || sdkLab.messageText });
  }

  async function resendFailedMessage(clientMsgId: string): Promise<void> {
    const message = messages.value.find((item) => item.clientMsgId === clientMsgId);
    if (!message) return;
    await sendBuiltMessage(message);
  }

  async function forwardMessagesToConversation(request: {
    conversationId: string;
    messageIds: string[];
    merge?: boolean;
    title?: string;
  }): Promise<Message> {
    // 必须传完整消息而不是 id 存根：转发的载荷要把原文内容嵌进去，核心侧的
    // forward_item_from_source 会读 content / senderId / conversationId。
    // 早先按契约传 { sourceMessageId }，反序列化成 IMMessage 时缺必填字段直接
    // INVALID_PARAMETER，转发每次都失败——契约本身写错了，已在 spec 侧改为
    // MessageList。
    const sources = request.messageIds.map((messageId) => {
      const found = messages.value.find((row) => messageMatchesId(row, messageId));
      if (!found) {
        throw new Error(translateFlare("error.forwardSourceMissing", { id: messageId }));
      }
      return found;
    });
    const draft = await client.messageBuilder.buildForward({
      conversationId: request.conversationId,
      sourceMessages: sources,
      merge: request.merge ?? false,
      title: request.title ?? "",
    });
    await sendBuiltMessage(draft);
    return draft;
  }

  async function sendEmoji(emoji: string): Promise<void> {
    await buildAndSendMessage("create_emoji", { emoji });
  }

  async function sendSticker(sticker: string | {
    stickerId: string;
    packageId?: string;
    url?: string;
    width?: number;
    height?: number;
    stickerFormat?: string;
    format?: string;
  }): Promise<void> {
    const payload = typeof sticker === "string" ? { stickerId: sticker } : sticker;
    await buildAndSendMessage("create_sticker", payload);
  }

  async function addReaction(messageId: string, emoji: string): Promise<void> {
    const conversationId = activeConversationId.value.trim();
    const target = messages.value.find((message) => messageMatchesId(message, messageId));
    if (!conversationId || !messageId || !emoji) return;
    const wireMessageId = target?.serverId?.trim() || messageId;
    const clientMsgId = target?.clientMsgId?.trim() || messageId;
    await client.messages.addReaction({
      conversationId,
      messageId: wireMessageId,
      clientMsgId,
      emoji,
    });
    patchLocalReaction(messageId, emoji, currentUserId.value.trim(), 1);
  }

  async function removeReaction(messageId: string, emoji: string): Promise<void> {
    const conversationId = activeConversationId.value.trim();
    const target = messages.value.find((message) => messageMatchesId(message, messageId));
    if (!conversationId || !messageId || !emoji) return;
    const wireMessageId = target?.serverId?.trim() || messageId;
    const clientMsgId = target?.clientMsgId?.trim() || messageId;
    await client.messages.removeReaction({
      conversationId,
      messageId: wireMessageId,
      clientMsgId,
      emoji,
    });
    patchLocalReaction(messageId, emoji, currentUserId.value.trim(), 2);
  }

  async function toggleReaction(messageId: string, emoji: string): Promise<void> {
    const userId = currentUserId.value.trim();
    const target = messages.value.find((message) => messageMatchesId(message, messageId));
    const active = target?.reactions?.some((reaction) =>
      reaction.emoji === emoji && (reaction.userIds ?? []).includes(userId),
    );
    if (active) {
      await removeReaction(messageId, emoji);
      return;
    }
    await addReaction(messageId, emoji);
  }

  async function saveActiveDraft(draft: string): Promise<void> {
    if (!activeConversationId.value) return;
    await clearConversationDraft(activeConversationId.value, draft);
  }

  function patchConversationDraft(conversationId: string, draft: string): void {
    const targetId = conversationId.trim();
    if (!targetId) return;
    let changed = false;
    conversations.value = conversations.value.map((item) => {
      if (item.conversationId !== targetId || item.draft === draft) return item;
      changed = true;
      return { ...item, draft };
    });
    if (activeConversation.value?.conversationId === targetId && activeConversation.value.draft !== draft) {
      activeConversation.value = { ...activeConversation.value, draft };
      changed = true;
    }
    if (changed) {
      refreshDerivedState();
    }
  }

  async function clearConversationDraft(conversationId: string, draft = ""): Promise<void> {
    if (!conversationId) return;
    patchConversationDraft(conversationId, draft);
    const retryDelays = [180, 420, 900] as const;
    for (let attempt = 0; attempt <= retryDelays.length; attempt += 1) {
      try {
        await client.conversations.updateConversationDraft({ conversationId, draft });
        patchConversationDraft(conversationId, draft);
        return;
      } catch (error) {
        const delay = retryDelays[attempt];
        if (!isDatabaseLockedError(error) || delay === undefined) {
          if (!draft && isTimeoutError(error)) return;
          log("draft_clear_failed", errorMessage(error));
          return;
        }
        await wait(delay);
      }
    }
  }

  async function sendTyping(typing = true): Promise<void> {
    if (!activeConversationId.value) return;
    if (connectionPhase.value !== "online") return;
    try {
      await client.messages.setTyping({ conversationId: activeConversationId.value, typing });
    } catch (error) {
      // Typing is best effort; a dropped link shows up in `connection://status`, not here.
      if (/OPERATION_TIMEOUT|NOT_CONNECTED|CLOSING|CLOSED|typing|realtime control/i.test(errorMessage(error))) return;
      throw error;
    }
  }

  async function searchActiveMessages(
    keyword: string,
    kinds: readonly MessageSearchKind[],
    timeRange: FlareSearchTimeRange = {},
  ): Promise<void> {
    const own = ++activeSearchGeneration;
    const conversationId = activeConversationId.value;
    const query = keyword.trim();
    messageSearchResults.value = [];
    if (!query) return;
    if (!validSearchTimeRange(timeRange)) throw new Error("搜索时间范围无效");
    try {
      const results = await searchMessages({
        conversationId,
        keyword: query,
        fromTime: timeRange.fromTime,
        toTime: timeRange.toTime,
        kinds: [...kinds],
        limit: 50,
        includeRecalled: false,
      });
      if (own === activeSearchGeneration && conversationId === activeConversationId.value) {
        messageSearchResults.value = [...results];
      }
    } catch (error) {
      if (own === activeSearchGeneration) throw error;
    }
  }

  async function editMessageText(messageId: string, text: string): Promise<void> {
    const targetId = messageId.trim();
    const nextText = text.trim();
    if (!targetId || !nextText) return;
    try {
      await client.messages.editTextByMessageId({
        messageId: targetId,
        text: nextText,
      });
    } catch (error) {
      log("edit.failed", errorMessage(error));
      throw error;
    }
  }

  async function setMessagePinned(
    messageId: string,
    pinned: boolean,
    options: { scope?: "conversation" | "self" } = {},
  ): Promise<void> {
    const targetId = messageId.trim();
    if (!targetId) return;
    const request = {
      messageId: targetId,
      scope: options.scope === "self" ? 1 : 0,
    };
    const call = pinned
      ? client.messages.pinMessageById(request)
      : client.messages.unpinMessageById(request);
    try {
      await call;
    } catch (error) {
      log(pinned ? "pin.failed" : "unpin.failed", errorMessage(error));
      throw error;
    }
  }

  async function deleteMessageForSelf(messageId: string): Promise<void> {
    const targetId = messageId.trim();
    if (!targetId) return;
    try {
      await client.messages.deleteMessageForSelf({
        messageId: targetId,
      });
      removeMessageById(targetId);
    } catch (error) {
      log("delete.failed", errorMessage(error));
      throw error;
    }
  }

  async function recallMessageById(messageId: string): Promise<void> {
    const targetId = messageId.trim();
    if (!targetId) return;
    try {
      await client.messages.recallMessage({
        messageId: targetId,
      });
    } catch (error) {
      log("recall.failed", errorMessage(error));
      throw error;
    }
  }


  return {
    sendText,
    sendTypedMessage,
    buildAndSendMessage,
    buildFromComposerAction,
    resendFailedMessage,
    forwardMessagesToConversation,
    sendEmoji,
    sendSticker,
    addReaction,
    removeReaction,
    toggleReaction,
    saveActiveDraft,
    clearConversationDraft,
    sendTyping,
    searchActiveMessages,
    editMessageText,
    setMessagePinned,
    deleteMessageForSelf,
    recallMessageById,
    invalidateActiveSearch,
  };
}
