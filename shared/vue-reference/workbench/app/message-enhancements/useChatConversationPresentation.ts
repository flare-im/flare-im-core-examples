import { computed, ref } from "vue";
import type { FlareSdkContext } from "../sdk/flareSdkContext";
import { conversationTitle, resolveConversationPeer } from "../shared/conversationTitle";
import { useFlareI18n } from "../shared/i18n";

type ComposerMentionCandidate = {
  userId: string;
  label?: string;
  avatarUrl?: string;
};

export function useChatConversationPresentation(sdk: FlareSdkContext) {
  const { t } = useFlareI18n();

  const peerPresenceStatus = ref<"online" | "offline" | "busy">("offline");
  // Receive-side typing text for the active conversation. Presence + TTL are computed in the
  // core (TypingAggregate); here we only turn "someone is typing" into the localized label.
  const activeTypingText = computed(() =>
    sdk.activeConversationTypingUsers.value.length > 0 ? t("chat.typing") : "",
  );

  const activeTitle = computed(() =>
    conversationTitle(sdk.activeConversation.value, sdk.currentUserId.value || sdk.form.userId) || t("nav.chat"),
  );
  const activeSubtitle = computed(() => {
    const item = sdk.activeConversation.value;
    if (!item) return "";
    if (item.conversationType === "group") {
      return t("chat.members", { count: item.membersCount ?? 0 });
    }
    if (item.conversationType === "ai") return t("chat.aiAssistant");
    if (peerPresenceStatus.value === "online") return t("chat.online");
    if (peerPresenceStatus.value === "busy") return t("chat.busy");
    return t("chat.offline");
  });

  const chatEmptyState = computed(() => {
    const conversation = sdk.activeConversation.value;
    const hasHistoryHint = Boolean(
      Boolean(conversation?.lastMessageId)
      || Boolean(conversation?.lastMessagePreview)
      || Boolean(conversation?.lastMessage?.messageId)
      || Number(conversation?.maxSeq ?? 0) > 0,
    );
    if (sdk.messageOpening.value || sdk.messageSyncing.value) {
      return {
        title: t("chat.emptySyncing"),
        detail: t("chat.emptySyncingHint"),
        loading: true,
        error: false,
      };
    }
    if (sdk.messageSyncError.value) {
      return {
        title: t("chat.emptySyncFailed"),
        detail: sdk.messageSyncError.value,
        loading: false,
        error: true,
      };
    }
    if (hasHistoryHint) {
      return {
        title: t("chat.emptyHistoryUnavailable"),
        detail: t("chat.emptyHistoryUnavailableHint"),
        loading: false,
        error: true,
      };
    }
    return {
      title: t("chat.emptyTitle"),
      detail: t("chat.emptyHint"),
      loading: false,
      error: false,
    };
  });

  function resolvePeerUserId(): string {
    const item = sdk.activeConversation.value;
    if (!item || item.conversationType !== "single") return "";
    const peer = resolveConversationPeer(item, sdk.currentUserId.value || sdk.form.userId);
    return peer?.userId?.trim() || item.channelId?.trim() || "";
  }

  const composerMentionCandidates = computed<ComposerMentionCandidate[]>(() => {
    const item = sdk.activeConversation.value;
    if (!item) return [];
    const currentUserId = (sdk.currentUserId.value || sdk.form.userId).trim();
    const candidates = new Map<string, ComposerMentionCandidate>();
    const add = (userId?: string, label?: string): void => {
      const id = userId?.trim();
      if (!id || id === currentUserId || candidates.has(id)) return;
      const display = label?.trim() || id;
      candidates.set(id, { userId: id, label: display });
    };

    for (const participant of item.participants ?? []) add(participant.userId, participant.nickname);
    for (const participant of item.memberPreview ?? []) add(participant.userId, participant.nickname);
    if (item.conversationType === "single") add(resolvePeerUserId(), activeTitle.value);

    const channel = item.channelId?.trim() ?? "";
    if (channel.startsWith("users:")) {
      for (const userId of channel.slice("users:".length).split(/[,\s，、;；|]+/)) add(userId, userId);
    }

    return [...candidates.values()].slice(0, 64);
  });

  function mapPresenceStatus(raw: string): "online" | "offline" | "busy" {
    const normalized = raw.toLowerCase();
    if (normalized.includes("busy") || normalized.includes("dnd")) return "busy";
    if (normalized.includes("online")) return "online";
    return "offline";
  }

  return { activeTitle, activeSubtitle, activeTypingText, peerPresenceStatus, chatEmptyState,
    composerMentionCandidates, resolvePeerUserId, mapPresenceStatus };
}
