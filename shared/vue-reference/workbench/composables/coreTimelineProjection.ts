import type { Ref } from "vue";
import type { Conversation, Message, ReactionEntry } from "@flare-im/sdk/web";
import type { ReactionChangedHint } from "./useFlareSessionBridge";

export function createCoreTimelineProjection(input: {
  activeConversationId: Ref<string>;
  conversations: Ref<Conversation[]>;
  messages: Ref<Message[]>;
  activeConversation: Ref<Conversation | undefined>;
  totalUnread: Ref<number>;
  activeLatestMessageId: Ref<string>;
  pinnedMessages: Ref<Message[]>;
}) {
  const {
    activeConversationId,
    conversations,
    messages,
    activeConversation,
    totalUnread,
    activeLatestMessageId,
    pinnedMessages,
  } = input;

  function messageMatchesId(message: Message, id: string): boolean {
    return Boolean(id && (message.serverId === id || message.clientMsgId === id));
  }

  function isPinnedMessage(message: Message): boolean {
    return message.attributes?.pinned === "true";
  }

  function currentSnapshotReadSeq(conversationId: string): number {
    const conversationSeq = conversations.value.find((item) => item.conversationId === conversationId)?.maxSeq ?? 0;
    const messageSeq = messages.value
      .filter((message) => message.conversationId === conversationId)
      .reduce((max, message) => Math.max(max, Number(message.conversationSeq) || 0), 0);
    return Math.max(conversationSeq, messageSeq);
  }

  function refreshDerivedState(): void {
    const activeId = activeConversationId.value.trim();
    totalUnread.value = conversations.value.reduce(
      (sum, item) => sum + Math.max(0, Number(item.unreadCount) || 0),
      0,
    );
    activeConversation.value = conversations.value.find((item) => item.conversationId === activeId);
    const activeMessages = messages.value.filter((message) => message.conversationId === activeId);
    const latest = activeMessages.reduce<Message | undefined>((current, message) => {
      if (!current) return message;
      const messageSeq = Number(message.conversationSeq) || 0;
      const currentSeq = Number(current.conversationSeq) || 0;
      if (messageSeq !== currentSeq) return messageSeq > currentSeq ? message : current;
      return (Number(message.createdAt) || 0) >= (Number(current.createdAt) || 0) ? message : current;
    }, undefined);
    activeLatestMessageId.value =
      activeConversation.value?.lastMessageId || latest?.serverId || latest?.clientMsgId || "";
    pinnedMessages.value = activeMessages.filter(isPinnedMessage);
  }

  function removeMessageById(messageId: string): void {
    const next = messages.value.filter((message) => !messageMatchesId(message, messageId));
    if (next.length === messages.value.length) return;
    messages.value = next;
    refreshDerivedState();
  }

  function applyReactionChanged(hint: ReactionChangedHint): void {
    const conversationId = (hint.conversationId ?? "").trim();
    const messageId = (hint.serverMsgId ?? "").trim();
    const emoji = (hint.emoji ?? "").trim();
    const userId = (hint.userId ?? "").trim();
    const action = Number(hint.action ?? 0);
    if (
      !conversationId ||
      conversationId !== activeConversationId.value.trim() ||
      !messageId ||
      !emoji ||
      !userId ||
      (action !== 1 && action !== 2)
    ) {
      return;
    }
    patchLocalReaction(messageId, emoji, userId, action);
  }

  function patchLocalReaction(messageId: string, emoji: string, userId: string, action: number): void {
    if (!messageId || !emoji || !userId || (action !== 1 && action !== 2)) return;

    let changed = false;
    messages.value = messages.value.map((message) => {
      if (!messageMatchesId(message, messageId)) return message;
      const reactions: ReactionEntry[] = (message.reactions ?? []).map((reaction) => ({
        ...reaction,
        userIds: [...(reaction.userIds ?? [])],
      }));
      const index = reactions.findIndex((reaction) => reaction.emoji === emoji);
      if (action === 1) {
        if (index >= 0) {
          const reaction = reactions[index];
          if (!reaction.userIds.includes(userId)) {
            reaction.userIds.push(userId);
            changed = true;
          }
          const nextCount = Math.max(Number(reaction.count) || 0, reaction.userIds.length);
          if (reaction.count !== nextCount) {
            reaction.count = nextCount;
            changed = true;
          }
        } else {
          reactions.push({ emoji, count: 1, userIds: [userId] });
          changed = true;
        }
      } else if (index >= 0) {
        const reaction = reactions[index];
        const nextUserIds = reaction.userIds.filter((id) => id !== userId);
        if (nextUserIds.length !== reaction.userIds.length || reaction.count !== nextUserIds.length) {
          changed = true;
        }
        reaction.userIds = nextUserIds;
        reaction.count = nextUserIds.length;
        if (reaction.count <= 0) {
          reactions.splice(index, 1);
        }
      }
      return { ...message, reactions };
    });
    if (changed) {
      refreshDerivedState();
    }
  }

  return {
    messageMatchesId,
    currentSnapshotReadSeq,
    refreshDerivedState,
    removeMessageById,
    applyReactionChanged,
    patchLocalReaction,
  };
}
