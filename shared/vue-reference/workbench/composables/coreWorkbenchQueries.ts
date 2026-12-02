import type { Ref } from "vue";
import type { Conversation, FlareImClient, Message } from "@flare-im/sdk/web";
import { translateFlare } from "@flare-im/vue-ui/i18n";
import { withTimeout } from "@flare-im/vue-ui/utils";
import type { createCoreWorkbenchViews } from "./coreWorkbenchViews";
import {
  FULL_HISTORY_BACKFILL_MAX_PAGES_PER_CALL,
  FULL_HISTORY_BACKFILL_MAX_ROUNDS,
  FULL_HISTORY_BACKFILL_SYNC_LIMIT,
  HISTORY_BACKFILL_CONVERSATION_TIMEOUT_MS,
  keepArchivedConversations,
  sdkOperationTimeoutError,
  type ConversationFilter,
  type ConversationFilterState,
  type ConversationRefreshOptions,
  type HomeSyncProgress,
  type MessageRefreshOptions,
  type SdkLabState,
} from "./coreClientSupport";

export function createCoreWorkbenchQueries(input: {
  client: FlareImClient;
  conversationFilters: ConversationFilterState;
  currentUserId: Ref<string>;
  homeSyncing: Ref<boolean>;
  messages: Ref<Message[]>;
  conversations: Ref<Conversation[]>;
  activeConversationId: Ref<string>;
  conversationSyncing: Ref<boolean>;
  conversationSyncError: Ref<string>;
  messageSyncing: Ref<boolean>;
  messageSyncError: Ref<string>;
  messageHasMore: Ref<boolean>;
  sdkLab: SdkLabState;
  views: Pick<ReturnType<typeof createCoreWorkbenchViews>, "ensureActiveConversationSelection" | "openConversationListView" | "openTimelineView" | "enterActiveConversation">;
  log: (label: string, detail?: string) => void;
  refreshDerivedState: () => void;
  setHomeSyncProgress: (progress: HomeSyncProgress) => void;
  errorMessage: (error: unknown) => string;
}) {
  const {
    client,
    conversationFilters,
    currentUserId,
    homeSyncing,
    messages,
    conversations,
    activeConversationId,
    conversationSyncing,
    conversationSyncError,
    messageSyncing,
    messageSyncError,
    messageHasMore,
    sdkLab,
    views,
    log,
    refreshDerivedState,
    setHomeSyncProgress,
    errorMessage,
  } = input;
  const { ensureActiveConversationSelection, openConversationListView, openTimelineView, enterActiveConversation } = views;

  async function listConversations(options: {
    query?: string;
    includeArchived?: boolean;
    offset?: number;
    limit?: number;
  } = {}): Promise<readonly Conversation[]> {
    if (options.query) {
      const response = await client.conversations.listConversationsByQuery({
        keyword: options.query,
        includeArchived: options.includeArchived ?? false,
        unreadOnly: false,
        mentionMeOnly: false,
        pinnedOnly: false,
        hasDraftOnly: false,
        hasMarkedMessages: false,
        conversationTypes: [],
        limit: options.limit,
      });
      return response.conversations;
    }
    if (options.offset !== undefined || options.limit !== undefined) {
      const response = await client.conversations.listConversationsPaginated({
        offset: options.offset ?? 0,
        limit: options.limit ?? 50,
        includeArchived: options.includeArchived ?? false,
      });
      return response.conversations;
    }
    const response = options.includeArchived
      ? await client.conversations.listConversationsIncludingArchived()
      : await client.conversations.listConversations();
    return response.conversations;
  }

  async function bootstrapHome(conversationLimit = 100) {
    return await client.conversations.bootstrapHomeTimeline({ conversationLimit });
  }

  async function openPeerConversationRaw(peerUserId: string): Promise<Conversation> {
    return await client.conversations.getOrCreateConversation({
      sourceId: peerUserId,
      conversationType: "single",
    });
  }

  async function openGroupConversationRaw(userIds: readonly string[]): Promise<Conversation> {
    return await client.conversations.getOrCreateGroupConversationByUserIds({
      userIds: [...userIds],
    });
  }

  function parseGroupMemberIds(raw: string): string[] {
    const ids = raw
      .split(/[\s,，、;；|]+/)
      .map((id) => id.trim())
      .filter((id) => id.length > 0);
    const current = currentUserId.value.trim();
    if (current) {
      ids.unshift(current);
    }
    return [...new Set(ids)];
  }

  async function backfillVisibleConversationHistories(reason: string): Promise<void> {
    const historyConversations = await listConversations({ includeArchived: true });
    const conversationIds = [
      ...new Set(historyConversations.map((item) => item.conversationId.trim()).filter(Boolean)),
    ];
    if (conversationIds.length === 0) return;

    const strict = reason === "manual_sync";
    let totalPages = 0;
    let completed = 0;
    const failures: string[] = [];

    for (const [index, conversationId] of conversationIds.entries()) {
      try {
        let round = 0;
        let response: Awaited<ReturnType<typeof client.sync.backfillConversationHistory>> | undefined;
        do {
          round += 1;
          if (homeSyncing.value) {
            setHomeSyncProgress({
              step: "history",
              title: translateFlare("sync.backfillTitle"),
              detail: translateFlare("sync.backfillDetail", { index: index + 1, total: conversationIds.length, round }),
              percent: Math.min(92, 72 + Math.round(((index + 1) / conversationIds.length) * 18)),
            });
          }
          const current = await withTimeout(
            Promise.resolve().then(() => client.sync.backfillConversationHistory({
              conversationId,
              limit: FULL_HISTORY_BACKFILL_SYNC_LIMIT,
              maxPages: FULL_HISTORY_BACKFILL_MAX_PAGES_PER_CALL,
            })),
            HISTORY_BACKFILL_CONVERSATION_TIMEOUT_MS,
            () => sdkOperationTimeoutError("sync.conversation_history_backfill", HISTORY_BACKFILL_CONVERSATION_TIMEOUT_MS),
          );
          response = current;
          totalPages += Number(current.pagesLoaded) || 0;
          if (current.completed || current.pagesLoaded <= 0) {
            break;
          }
        } while (round < FULL_HISTORY_BACKFILL_MAX_ROUNDS);

        if (!response?.completed) {
          const detail = `${conversationId}: history backfill incomplete after ${round} rounds`;
          failures.push(detail);
          log("history_backfill_incomplete", `${reason}:${detail}`);
          if (strict) {
            throw new Error(detail);
          }
          continue;
        }

        completed += 1;
        log(
          "history_backfill",
          `${reason}:${conversationId}:rounds=${round}:oldest=${response.oldestSeqAfter}:done=${response.completed}`,
        );
      } catch (error) {
        const detail = `${conversationId}: ${errorMessage(error)}`;
        failures.push(detail);
        log("history_backfill_failed", `${reason}:${detail}`);
        if (strict) {
          throw error;
        }
      }
    }

    if (failures.length > 0) {
      const detail = translateFlare("sync.backfillIncomplete", { failed: failures.length, total: conversationIds.length, detail: failures.slice(0, 3).join("; ") });
      if (strict) {
        throw new Error(detail);
      }
      log("history_backfill_degraded", `${reason}:${detail}`);
      return;
    }

    log("history_backfill_done", `${reason}:${completed}/${conversationIds.length}:pages=${totalPages}`);
  }

  async function refreshConversations(options: ConversationRefreshOptions = {}): Promise<void> {
    if (!options.silent) {
      conversationSyncing.value = true;
      conversationSyncError.value = "";
    }
    try {
      const filter = conversationFilters.filter;
      let nextConversations: Conversation[];
      if (filter === "archived") {
        // includeArchived 的语义是"额外带上归档会话"，不是"只要归档会话"。
        // 直接拿它当归档筛选用，列表会原样返回全部会话——筛选看起来生效了
        // （高亮切了），内容却一条没少。SDK 没有 archivedOnly 查询，所以在
        // 取回后按 isArchived 收窄。
        nextConversations = keepArchivedConversations(
          await listConversations({ includeArchived: true }),
        );
      } else if (conversationFilters.includeArchived) {
        nextConversations = [...await listConversations({ includeArchived: true })];
      } else if (conversationFilters.conversationType) {
        const response = await client.conversations.listConversationsByQuery({
          keyword: "",
          includeArchived: conversationFilters.includeArchived,
          unreadOnly: filter === "unread",
          mentionMeOnly: filter === "mention",
          pinnedOnly: filter === "pinned",
          hasDraftOnly: filter === "draft",
          hasMarkedMessages: false,
          conversationTypes: conversationFilters.conversationType ? [conversationFilters.conversationType as never] : [],
          limit: 100,
        });
        nextConversations = [...response.conversations];
      } else if (filter !== "all") {
        const response = await client.conversations.listConversationsByQuery({
          keyword: "",
          includeArchived: conversationFilters.includeArchived,
          unreadOnly: filter === "unread",
          mentionMeOnly: filter === "mention",
          pinnedOnly: filter === "pinned",
          hasDraftOnly: filter === "draft",
          hasMarkedMessages: false,
          conversationTypes: [],
          limit: 100,
        });
        nextConversations = [...response.conversations];
      } else {
        const snapshot = await bootstrapHome(100);
        nextConversations = [...snapshot.conversations];
      }
      if (filter === "unread") {
        nextConversations = nextConversations.filter((item) => Number(item.unreadCount) > 0);
      }
      if (filter === "muted") {
        nextConversations = nextConversations.filter((item) => item.isMuted);
      }
      conversations.value = nextConversations.filter((item) => item.conversationId.trim());
      if (!activeConversationId.value) {
        ensureActiveConversationSelection();
      }
      refreshDerivedState();
      await openConversationListView("refresh");
    } catch (error) {
      if (!options.silent) {
        conversationSyncError.value = errorMessage(error);
        log("conversation_sync_failed", conversationSyncError.value);
      }
      throw error;
    } finally {
      if (!options.silent) {
        conversationSyncing.value = false;
      }
    }
  }

  async function setConversationFilter(filter: ConversationFilter): Promise<void> {
    conversationFilters.filter = filter;
    conversationFilters.includeArchived = filter === "archived";
    await refreshConversations();
  }

  async function refreshMessages(
    conversationId = activeConversationId.value,
    options: MessageRefreshOptions = {},
  ): Promise<void> {
    messageSyncError.value = "";
    const targetId = conversationId.trim();
    if (!targetId) {
      messages.value = [];
      messageHasMore.value = false;
      refreshDerivedState();
      return;
    }
    if (!options.silent) {
      messageSyncing.value = true;
    }
    try {
      if (activeConversationId.value.trim() !== targetId) return;
      await openTimelineView(targetId, options.silent ? "silent_refresh" : "refresh", { force: true });
    } catch (error) {
      const detail = errorMessage(error);
      log("message_sync_failed", detail);
      messageSyncError.value = detail;
      throw error;
    } finally {
      if (!options.silent) {
        messageSyncing.value = false;
      }
    }
  }

  async function searchConversationsWithKeyword(keyword: string): Promise<void> {
    const query = keyword.trim();
    conversationSyncing.value = true;
    conversationSyncError.value = "";
    try {
      if (!query) {
        await refreshConversations();
        return;
      }
      const response = await client.conversations.listConversationsByQuery({
        keyword: query,
        includeArchived: conversationFilters.includeArchived,
        unreadOnly: false,
        mentionMeOnly: false,
        pinnedOnly: false,
        hasDraftOnly: false,
        hasMarkedMessages: false,
        conversationTypes: [],
        limit: 100,
      });
      conversations.value = [...response.conversations];
      refreshDerivedState();
    } catch (error) {
      conversationSyncError.value = errorMessage(error);
      throw error;
    } finally {
      conversationSyncing.value = false;
    }
  }

  async function selectConversation(conversationId: string): Promise<void> {
    activeConversationId.value = conversationId;
    refreshDerivedState();
    await enterActiveConversation("select");
  }

  async function openPeerConversation(conversationType: "single" | "group" = "single", peerUserId?: string): Promise<void> {
    const resolvedPeer = (peerUserId ?? sdkLab.peerUserId).trim();
    if (!resolvedPeer) return;
    sdkLab.peerUserId = resolvedPeer;
    const conversation = conversationType === "group"
      ? await openGroupConversationRaw(parseGroupMemberIds(resolvedPeer))
      : await openPeerConversationRaw(resolvedPeer);
    activeConversationId.value = conversation.conversationId;
    await refreshConversations();
    await openTimelineView(conversation.conversationId, "open_peer");
    refreshDerivedState();
  }

  return {
    listConversations,
    refreshConversations,
    refreshMessages,
    backfillVisibleConversationHistories,
    setConversationFilter,
    searchConversationsWithKeyword,
    selectConversation,
    openPeerConversation,
  };
}
