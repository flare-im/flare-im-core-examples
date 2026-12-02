import { computed, onBeforeUnmount, ref, watch } from "vue";
import { useRouter } from "vue-router";
import { MessageSearchKind } from "@flare-im/sdk/web";
import type { FlareSearchResultGroup, FlareSearchResultItem } from "@flare-im/vue-ui/contracts";
import {
  ChatbubbleEllipsesOutline, DocumentTextOutline, FileTrayOutline, ImageOutline,
  MicOutline, SearchOutline, VideocamOutline,
} from "@flare-im/vue-ui/icon-glyphs";
import { displayTextFromStoredPreview, previewTextFromMessageContent } from "@flare-im/vue-ui/utils";
import { describeSdkError } from "../../shared/errors/describeSdkError";
import type { FlareSdkContext } from "../sdk/flareSdkContext";
import { useFlareI18n } from "../shared/i18n";

type MessageIdentity = { readonly serverId: string; readonly clientMsgId: string };
type ChatSearchResultMessage = MessageIdentity & {
  readonly content?: {
    readonly contentType?: string;
    readonly data?: Record<string, unknown>;
  };
  readonly textPreview?: string;
  readonly senderDisplayName?: string;
  readonly senderName?: string;
  readonly senderId?: string;
  readonly createdAt?: number;
  readonly clientCreatedAt?: number;
  readonly conversationSeq?: number;
};
export type ChatSearchKindValue = "all" | "text" | "media" | "image" | "video" | "audio" | "file";

export function useWorkbenchSearch(sdk: FlareSdkContext) {
  const { t, locale } = useFlareI18n();
  const router = useRouter();

  const chatSearchOpen = ref(false);
  const messageLocation = ref<{ conversationId: string; messageId: string } | null>(null);
  const chatSearchQuery = ref("");
  const chatSearchKind = ref<ChatSearchKindValue>("all");
  const chatSearchLoading = ref(false);
  let searchGeneration = 0;
  function invalidateSearchPresentation() {
    messageLocation.value = null;
    searchGeneration += 1;
    chatSearchLoading.value = false;
    chatSearchError.value = '';
    chatSearchSearched.value = false;
  }
  watch([sdk.activeConversationId, sdk.currentUserId], invalidateSearchPresentation, { flush: 'sync' });
  onBeforeUnmount(invalidateSearchPresentation);
  const chatSearchSearched = ref(false);
  const chatSearchError = ref("");
  const chatSearchLastQuery = ref("");
  const chatSearchLastKind = ref<ChatSearchKindValue>("all");

  const chatSearchResults = computed(() => sdk.messageSearchResults.value);
  const chatSearchCanSubmit = computed(() =>
    Boolean(sdk.activeConversationId.value && chatSearchQuery.value.trim() && !chatSearchLoading.value),
  );
  const chatSearchLastKindLabel = computed(() =>
    chatSearchKindOptions.find((option) => option.value === chatSearchLastKind.value)?.label ?? t("workbench.kind.all"),
  );

  const chatSearchKindOptions = [
    { label: t("workbench.kind.all"), value: "all", icon: ChatbubbleEllipsesOutline },
    { label: t("workbench.kind.text"), value: "text", icon: DocumentTextOutline },
    { label: t("workbench.kind.media"), value: "media", icon: FileTrayOutline },
    { label: t("workbench.kind.image"), value: "image", icon: ImageOutline },
    { label: t("workbench.kind.video"), value: "video", icon: VideocamOutline },
    { label: t("workbench.kind.audio"), value: "audio", icon: MicOutline },
    { label: t("workbench.kind.file"), value: "file", icon: FileTrayOutline },
  ] satisfies Array<{ label: string; value: ChatSearchKindValue; icon: typeof SearchOutline }>;

  function findMessage(id: string) {
    if (!id) return null;
    return (
      sdk.messages.value.find((m) => m.serverId === id || m.clientMsgId === id) ??
      chatSearchResults.value.find((m) => m.serverId === id || m.clientMsgId === id) ??
      null
    );
  }

  function messageId(message: MessageIdentity): string {
    return message.serverId || message.clientMsgId;
  }

  function chatSearchResultText(message: ChatSearchResultMessage): string {
    const contentText = previewTextFromMessageContent(message.content, locale.value).trim();
    if (contentText) return contentText;
    const storedPreview = displayTextFromStoredPreview(message.textPreview ?? "", locale.value).trim();
    if (storedPreview) return storedPreview;
    return chatSearchResultKindLabel(message);
  }

  function chatSearchResultKindLabel(message: ChatSearchResultMessage & { readonly content?: { readonly contentType?: string } }): string {
    const type = message.content?.contentType ?? "";
    if (type === "image") return t("workbench.kind.image");
    if (type === "video") return t("workbench.kind.video");
    if (type === "audio") return t("workbench.kind.audio");
    if (type === "file") return t("workbench.kind.file");
    if (type === "sticker") return t("workbench.kind.sticker");
    if (type === "emoji") return t("workbench.kind.emoji");
    return t("workbench.kind.message");
  }

  function chatSearchResultSender(message: ChatSearchResultMessage): string {
    return message.senderDisplayName?.trim() || message.senderName?.trim() || message.senderId || t("workbench.unknownMember");
  }

  function chatSearchResultTime(message: ChatSearchResultMessage): string {
    const timestamp = Number(message.createdAt || message.clientCreatedAt || 0);
    if (!Number.isFinite(timestamp) || timestamp <= 0) return t("workbench.justNow");
    const date = new Date(timestamp);
    const now = new Date();
    const sameDay =
      date.getFullYear() === now.getFullYear() &&
      date.getMonth() === now.getMonth() &&
      date.getDate() === now.getDate();
    const time = new Intl.DateTimeFormat("zh-CN", {
      hour: "2-digit",
      minute: "2-digit",
      hour12: false,
    }).format(date);
    if (sameDay) return time;
    return t("workbench.monthDayTime", { month: date.getMonth() + 1, day: date.getDate(), time });
  }

  const chatSearchGroups = computed<FlareSearchResultGroup[]>(() => [{
    kind: "message",
    label: `${chatSearchLastKindLabel.value} · ${chatSearchResults.value.length}`,
    items: chatSearchResults.value.map((result) => ({
      id: messageId(result),
      kind: "message",
      title: chatSearchResultSender(result),
      subtitle: chatSearchResultText(result),
      meta: chatSearchResultTime(result),
    })),
  }]);

  function openSearchItem(item: FlareSearchResultItem): void {
    const result = chatSearchResults.value.find((entry) => messageId(entry) === item.id);
    if (result) openSearchResult(result);
  }

  function openSearchResult(message: ChatSearchResultMessage): void {
    const id = messageId(message);
    if (!id || !sdk.activeConversationId.value) return;
    messageLocation.value = { conversationId: sdk.activeConversationId.value, messageId: id };
    chatSearchOpen.value = false;
    void router.push({ name: 'chat' });
  }

  function selectChatSearchKind(value: ChatSearchKindValue): void {
    chatSearchKind.value = value;
    if (!chatSearchQuery.value.trim()) return;
    void searchMessages();
  }

  async function searchMessages(): Promise<void> {
    const own = ++searchGeneration;
    const query = chatSearchQuery.value.trim();
    chatSearchLoading.value = false;
    chatSearchError.value = "";
    chatSearchSearched.value = Boolean(query);
    if (!query) {
      await sdk.searchActiveMessages("", []);
      return;
    }
    if (!sdk.activeConversationId.value) {
      chatSearchError.value = t("workbench.selectOneConvFirst");
      return;
    }
    chatSearchLoading.value = true;
    chatSearchLastQuery.value = query;
    chatSearchLastKind.value = chatSearchKind.value;
    try {
      await sdk.searchActiveMessages(query, selectedChatSearchKinds());
    } catch (error) {
      if (own === searchGeneration) chatSearchError.value = searchErrorText(error);
    } finally {
      if (own === searchGeneration) chatSearchLoading.value = false;
    }
  }

  function selectedChatSearchKinds(): MessageSearchKind[] {
    switch (chatSearchKind.value) {
      case "text":
        return [MessageSearchKind.Text];
      case "media":
        return [MessageSearchKind.Media];
      case "image":
        return [MessageSearchKind.Image];
      case "video":
        return [MessageSearchKind.Video];
      case "audio":
        return [MessageSearchKind.Audio];
      case "file":
        return [MessageSearchKind.File];
      default:
        return [MessageSearchKind.Message];
    }
  }

  function searchErrorText(error: unknown): string {
    return describeSdkError(error, t("workbench.searchUnavailable"));
  }

  return {
    chatSearchOpen, messageLocation, findMessage, chatSearchQuery, chatSearchLoading, chatSearchCanSubmit,
    chatSearchKind, chatSearchKindOptions, selectChatSearchKind, chatSearchError, chatSearchSearched,
    chatSearchGroups, chatSearchLastQuery, openSearchItem, searchMessages,
  };
}
