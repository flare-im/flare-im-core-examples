import { computed, onBeforeUnmount, reactive, readonly, ref, shallowRef, watch } from "vue";
import { translateFlare } from "@flare-im/vue-ui/i18n";
import type { ConnectionStatus, Conversation, FlareImClient, Message, MessageBuildCatalogEntry } from "@flare-im/sdk/web";
import { MessageContentType } from "@flare-im/sdk/web";
import { bindFlareSessionEvents, reportSdkError } from "./useFlareSessionBridge";
import { createCoreMessageGateway } from "./coreMessageGateway";
import { createCoreWorkbenchViews } from "./coreWorkbenchViews";
import { createCoreWorkbenchOutbound } from "./coreWorkbenchOutbound";
import { createCoreWorkbenchSession } from "./coreWorkbenchSession";
import { createCoreWorkbenchActions } from "./coreWorkbenchActions";
import { createCoreTimelineProjection } from "./coreTimelineProjection";
import { createCoreWorkbenchQueries } from "./coreWorkbenchQueries";
import { createCoreWorkbenchRealtime } from "./coreWorkbenchRealtime";
import {
  clearSavedSessionProfile,
  makeFormDefaults,
  messageDispatchOptions,
  sdkLabDefaults,
  type ConversationFilterState,
  type CoreDiagnosticsSnapshot,
  type HomeSyncProgress,
  type RuntimeEventLogItem,
  type SdkRuntimeStatus,
  type UseFlareCoreClientOptions,
} from "./coreClientSupport";

export {
  keepArchivedConversations,
  readLoginEnvText,
  normalizeLoginIdentityForSdk,
  presenceStatusFromCoreDto,
  loadSavedSessionProfile,
  persistSavedSessionProfile,
  clearSavedSessionProfile,
  shouldRefreshTimelineAfterDispatch,
  MARK_TYPE_IMPORTANT,
  DEFAULT_MARK_COLOR,
  buildMessageDispatchParams,
  type LoginFormState,
  type SdkRuntimeStatus,
  type LoginIdentity,
  type RuntimeEventLogItem,
  type HomeSyncProgress,
  type SdkLabState,
  type ConversationFilter,
  type ConversationFilterState,
  type UseFlareCoreClientOptions,
  type SavedSessionProfile,
} from "./coreClientSupport";
export { getMessageText } from "@flare-im/vue-ui/utils";

export function useFlareCoreClient(options: UseFlareCoreClientOptions) {
  const env = options.env ?? {};
  const defaultSdkRuntimeStatus = options.runtimeStatus ?? "browser-wasm";
  const appClient = options.createClient();
  const client = appClient;
  const form = reactive({ ...makeFormDefaults(env) });
  // A build without an access configuration cannot connect anywhere: the sign-in page says why and offers no sign-in.
  const endpointConfigError = ref(sdkConfigProblem());
  const sdkLab = reactive({ ...sdkLabDefaults });
  const conversationFilters = reactive<ConversationFilterState>({
    filter: "all",
    includeArchived: false,
    conversationType: "",
  });

  const initialized = ref(false);
  const loggedIn = ref(false);
  const busy = ref(false);
  /**
   * The core's `connection://status`, whole as it arrives (null before the SDK has reported one). The app shell
   * hands it to the kit's `FlareConnectionNotice` unchanged; flows here read only its phase.
   */
  const connectionStatus = shallowRef<ConnectionStatus | null>(null);
  const connectionPhase = computed(() => connectionStatus.value?.phase ?? "idle");
  const currentUserId = ref("");
  const sessionActive = ref(false);
  const isConnected = ref(false);
  const homeSyncing = ref(false);
  const homeSyncReady = ref(false);
  const homeSyncError = ref("");
  const homeSyncProgress = ref<HomeSyncProgress>({
    step: "idle",
    title: translateFlare("sync.prepareTitle"),
    detail: translateFlare("sync.prepareDetail"),
    percent: 0,
  });
  const sdkRuntimeStatus = ref<SdkRuntimeStatus>(defaultSdkRuntimeStatus);
  const activeConversationId = ref("");
  const conversations = ref<Conversation[]>([]);
  const messages = ref<Message[]>([]);
  const messageSearchResults = ref<Message[]>([]);
  const diagnostics = ref<Record<string, unknown>>({});
  const events = ref<RuntimeEventLogItem[]>([]);
  const conversationSyncing = ref(false);
  const conversationSyncError = ref("");
  const messageSyncing = ref(false);
  const messageOpening = ref(false);
  const messageSyncError = ref("");
  const labBusy = ref(false);
  const labResult = ref<Record<string, unknown>>({});
  const activeConversation = ref<Conversation>();

  const totalUnread = ref(0);
  const activeLatestMessageId = ref("");
  const pinnedMessages = ref<Message[]>([]);
  const messageBuildCatalog = ref<MessageBuildCatalogEntry[]>([]);
  const messageHasMore = ref(true);
  const loadingOlderMessages = ref(false);
  const messageBuildOptions = computed(() => {
    return messageBuildCatalog.value.map((entry) => ({
      label: `${entry.method} · ${entry.contentType}${entry.stability === "stable" ? "" : ` · ${entry.stability}`}`,
      value: String(entry.op),
    }));
  });

  // WASM 运行时预热：app 挂载（登录屏渲染）即后台加载+实例化 3.2MB 运行时，
  // 用户输入账号期间完成下载/编译，登录点击不再背 wasm 冷加载。
  // sdk.version 是无会话直连操作；失败静默（登录路径会正常重试加载）。
  if (typeof window !== "undefined") {
    void Promise.resolve()
      .then(() => client.diagnostics.getSdkVersion())
      .catch(() => {});
  }

  let eventId = 1;
  let messageOpeningTimer: ReturnType<typeof setTimeout> | undefined;
  const outgoingActivity = { lastSendAt: 0, activeSends: 0 };

  const {
    sendMessageUntilSettled,
    buildTypedMessage,
    searchMessages,
    dispatchMessage,
  } = createCoreMessageGateway(client);

  const {
    messageMatchesId, currentSnapshotReadSeq, refreshDerivedState, removeMessageById,
    applyReactionChanged, patchLocalReaction,
  } = createCoreTimelineProjection({
    activeConversationId, conversations, messages, activeConversation, totalUnread,
    activeLatestMessageId, pinnedMessages,
  });

  const views = createCoreWorkbenchViews({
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
  });

  const {
    applyConversationListViewSnapshot,
    handleViewUpdate,
    openConversationListView,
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
  } = views;

  const {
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
  } = createCoreWorkbenchOutbound({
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
    outgoingActivity
  });

  const {
    initBeforeSignIn,
    initializeAndLogin,
    hasSavedSession,
    resumeSavedSession,
    syncHomeBeforeEnter,
    upsertUserProfiles,
  } = createCoreWorkbenchSession({
    defaultSdkRuntimeStatus,
    client,
    form,
    endpointConfigError,
    initialized,
    loggedIn,
    busy,
    connectionStatus,
    currentUserId,
    sessionActive,
    isConnected,
    homeSyncing,
    homeSyncReady,
    homeSyncError,
    sdkRuntimeStatus,
    conversations,
    messageBuildCatalog,
    refreshCoreDiagnostics,
    refreshCoreMessageBuildCatalog,
    applyConversationListViewSnapshot,
    openConversationListView,
    closeOpenViews,
    ensureActiveConversationSelection,
    log,
    nowMs,
    logDuration,
    refreshDerivedState,
    refreshConnectionStatusSafely,
    setHomeSyncProgress,
    errorMessage,
    errorPayload,
    isTokenRejectedError,
    isRuntimeUnavailableError,
    options,
  });

  const {
    listConversations, refreshConversations, refreshMessages, backfillVisibleConversationHistories,
    setConversationFilter, searchConversationsWithKeyword, selectConversation, openPeerConversation,
  } = createCoreWorkbenchQueries({
    client, conversationFilters, currentUserId, homeSyncing, messages, conversations,
    activeConversationId, conversationSyncing, conversationSyncError, messageSyncing, messageSyncError,
    messageHasMore, sdkLab, views, log, refreshDerivedState, setHomeSyncProgress, errorMessage,
  });

  const {
    runDispatch,
    syncActiveConversation,
    refreshActiveChat,
    deleteActiveConversation,
    syncConversationsFromServer,
    runConversationOperation,
    setConversationNotifyAll,
    runSyncOperation,
    runPresenceOperation,
    runMediaOperation,
    runCapabilityOperation,
    runConnectionOperation,
    reconnectNow,
    signInAgain,
    runSessionOperation,
    runEventOperation,
  } = createCoreWorkbenchActions({
    client,
    form,
    sdkLab,
    initialized,
    loggedIn,
    connectionStatus,
    currentUserId,
    homeSyncReady,
    activeConversationId,
    messages,
    conversationSyncing,
    conversationSyncError,
    messageSyncing,
    messageSyncError,
    labResult,
    activeLatestMessageId,
    listConversations,
    dispatchMessage,
    refreshCoreDiagnostics,
    markConversationRead,
    syncMessagesFromKnownCursor,
    syncConversationSummaries,
    backfillVisibleConversationHistories,
    log,
    refreshDerivedState,
    resetMessageOpening,
    refreshConnectionStatus,
    refreshConnectionStatusSafely,
    errorMessage,
    runLab,
    refreshConversations,
    refreshMessages,
    logout
  });

  watch([activeConversationId, currentUserId], invalidateActiveSearch, { flush: 'sync' });

  async function refreshCoreDiagnostics(): Promise<CoreDiagnosticsSnapshot> {
    const [
      sdkVersion,
      ffiContract,
      dataRoot,
      runtimeHealth,
      currentUser,
      active,
      connected,
      status,
    ] = await Promise.all([
      client.diagnostics.getSdkVersion(),
      client.diagnostics.getFfiContractVersion(),
      client.diagnostics.getDataRoot(),
      client.diagnostics.getRuntimeHealth(),
      client.currentUserId(),
      client.sessionActive(),
      client.isConnected(),
      client.connection.getStatus(),
    ]);
    return {
      sdkVersion,
      ffiContract,
      dataRoot,
      runtimeHealth,
      currentUser,
      sessionActive: active,
      isConnected: connected,
      connectionStatus: status,
    };
  }

  async function refreshCoreMessageBuildCatalog(): Promise<readonly MessageBuildCatalogEntry[]> {
    const response = await client.messageBuilder.listSupportedBuildOperations();
    return response.entries;
  }


  /** Why this build cannot connect anywhere, or "" when it can. */
  function sdkConfigProblem(): string {
    try {
      options.sdkConfig();
      return "";
    } catch (error) {
      return errorMessage(error);
    }
  }

  function log(label: string, detail = ""): void {
    events.value = [{ id: eventId++, label, detail, at: Date.now() }, ...events.value].slice(0, 24);
    if (typeof console !== "undefined") {
      console.info("[flare-web]", label, detail);
    }
  }

  function nowMs(): number {
    return typeof performance !== "undefined" ? performance.now() : Date.now();
  }

  function logDuration(label: string, start: number): void {
    const detail = `${Math.round(nowMs() - start)}ms`;
    log(label, detail);
    if (typeof console !== "undefined") {
      console.info("[flare-web]", label, detail);
    }
  }

  function beginMessageOpening(): void {
    if (messageOpeningTimer) {
      clearTimeout(messageOpeningTimer);
      messageOpeningTimer = undefined;
    }
    messageOpening.value = true;
  }

  function finishMessageOpening(conversationId: string): void {
    if (messageOpeningTimer) {
      clearTimeout(messageOpeningTimer);
    }
    messageOpeningTimer = setTimeout(() => {
      if (activeConversationId.value === conversationId) {
        messageOpening.value = false;
      }
      messageOpeningTimer = undefined;
    }, 240);
  }

  function resetMessageOpening(): void {
    if (messageOpeningTimer) {
      clearTimeout(messageOpeningTimer);
      messageOpeningTimer = undefined;
    }
    messageOpening.value = false;
  }

  /** Takes the core's current status: the `connection://status` events keep it current after that. */
  async function refreshConnectionStatus(): Promise<void> {
    connectionStatus.value = await client.connection.getStatus();
  }

  async function refreshConnectionStatusSafely(reason: string): Promise<void> {
    try {
      await refreshConnectionStatus();
    } catch (error) {
      log("connection_status_refresh_failed", `${reason}: ${errorMessage(error)}`);
    }
  }

  function setHomeSyncProgress(progress: HomeSyncProgress): void {
    homeSyncProgress.value = progress;
  }

  function errorMessage(error: unknown): string {
    return error instanceof Error ? error.message : String(error);
  }

  function isDatabaseLockedError(error: unknown): boolean {
    return /database is locked|code:\s*(5|517)\b/i.test(errorMessage(error));
  }

  function isTimeoutError(error: unknown): boolean {
    const code = error && typeof error === "object"
      ? (error as { code?: unknown }).code
      : undefined;
    return code === "timeout" || /timed out|invoke_timeout/i.test(errorMessage(error));
  }

  function wait(ms: number): Promise<void> {
    return new Promise((resolve) => setTimeout(resolve, ms));
  }

  function errorPayload(error: unknown, operation: string): Record<string, unknown> {
    return reportSdkError(error, operation);
  }

  /** 传输层把「CONNECT_ACK 之前被服务端断开」升级成了 AUTHENTICATION_FAILED，这里识别它。 */
  function isTokenRejectedError(error: unknown): boolean {
    return /AUTHENTICATION_FAILED|TOKEN_REJECTED/.test(errorMessage(error));
  }

  function isRuntimeUnavailableError(error: unknown): boolean {
    if (!error || typeof error !== "object") {
      return false;
    }
    const shaped = error as { code?: unknown; operation?: unknown };
    return shaped.code === "runtimeUnavailable" || shaped.operation === "wasm.load";
  }

  async function runLab(
    operation: string,
    action: () => Promise<unknown>,
  ): Promise<void> {
    labBusy.value = true;
    try {
      const result = await action();
      labResult.value = result === undefined ? { ok: true, operation } : { operation, result };
      log(operation, "ok");
    } catch (error) {
      labResult.value = errorPayload(error, operation);
      log(`${operation}_failed`, errorMessage(error));
    } finally {
      labBusy.value = false;
    }
  }

  async function runSessionDiagnostics(): Promise<void> {
    labBusy.value = true;
    try {
      const appDiagnostics = await refreshCoreDiagnostics();
      diagnostics.value = {
        sdkVersion: {
          ...appDiagnostics.sdkVersion,
          coreSdk: "flare-im-core-sdk",
          adapterBoundary: "TypeScript SDK -> flare-im-core-engine/bindings/wasm (real IMClient)",
          wasmBinding: {
            status: sdkRuntimeStatus.value,
            source: "flare-im-core-engine/bindings/wasm",
          },
        },
        ffi: appDiagnostics.ffiContract,
        dataRoot: appDiagnostics.dataRoot,
        runtimeHealth: appDiagnostics.runtimeHealth,
        currentUser: appDiagnostics.currentUser,
        sessionActive: appDiagnostics.sessionActive,
        isConnected: appDiagnostics.isConnected,
        connectionStatus: appDiagnostics.connectionStatus,
      };
      connectionStatus.value = appDiagnostics.connectionStatus;
      labResult.value = diagnostics.value;
      log("diagnostics", appDiagnostics.connectionStatus.phase);
      messageBuildCatalog.value = [...await refreshCoreMessageBuildCatalog()];
    } finally {
      labBusy.value = false;
    }
  }

  async function logout(): Promise<void> {
    invalidateActiveSearch();
    clearSavedSessionProfile();
    await disposeOpenViewsAndEvents("logout");
    await client.logout();
    loggedIn.value = false;
    homeSyncReady.value = false;
    homeSyncing.value = false;
    resetMessageOpening();
    messageSyncing.value = false;
    resetViewTracking();
    homeSyncError.value = "";
    setHomeSyncProgress({
      step: "idle",
      title: translateFlare("sync.prepareTitle"),
      detail: translateFlare("sync.prepareDetail"),
      percent: 0,
    });
    await refreshConnectionStatusSafely("logout");
    log("logout", "session closed");
  }

  const {
    activeConversationTypingUsers, peerPresence, handleIncomingMessage, applyPresenceChanged,
    refreshActivePeerPresence, startRealtimeSafetyPoll, stopRealtimeRefresh,
  } = createCoreWorkbenchRealtime({
    client, activeConversationId, currentUserId, connectionPhase, loggedIn, messageOpening,
    messageSyncing, loadingOlderMessages, outgoingActivity, syncMessagesFromKnownCursor,
    hasActiveTimeline, refreshConversations, refreshMessages, log, errorMessage,
  });

  let disposeSessionBridge: (() => void) | undefined;
  if (appClient) {
    disposeSessionBridge = bindFlareSessionEvents({
      appClient,
      events,
      connectionStatus,
      loggedIn,
      onIncomingMessage: handleIncomingMessage,
      onPresenceChanged: applyPresenceChanged,
      onReactionChanged: applyReactionChanged,
      onViewUpdated: handleViewUpdate,
    });
  }

  startRealtimeSafetyPoll();

  onBeforeUnmount(() => {
    invalidateActiveSearch();
    stopRealtimeRefresh();
    disposeSessionBridge?.();
    resetMessageOpening();
    cancelPendingMarkRead();
    void (async () => {
      await disposeOpenViewsAndEvents("unmount");
      await appClient?.dispose();
    })().catch((error) => {
      log("sdk_dispose_failed", errorMessage(error));
    });
  });

  return {
    appClient,
    client: client as FlareImClient,
    form,
    conversationFilters,
    initialized: readonly(initialized),
    loggedIn: readonly(loggedIn),
    busy: readonly(busy),
    endpointConfigError: readonly(endpointConfigError),
    connectionStatus: readonly(connectionStatus),
    connectionPhase,
    currentUserId: readonly(currentUserId),
    sessionActive: readonly(sessionActive),
    isConnected: readonly(isConnected),
    homeSyncing: readonly(homeSyncing),
    homeSyncReady: readonly(homeSyncReady),
    homeSyncError: readonly(homeSyncError),
    homeSyncProgress: readonly(homeSyncProgress),
    sdkRuntimeStatus: readonly(sdkRuntimeStatus),
    activeConversationId: readonly(activeConversationId),
    activeConversation,
    peerPresence: readonly(peerPresence),
    conversations: readonly(conversations),
    messages: readonly(messages),
    messageSearchResults: readonly(messageSearchResults),
    pinnedMessages: readonly(pinnedMessages),
    messageBuildCatalog: readonly(messageBuildCatalog),
    messageBuildOptions,
    messageDispatchOptions,
    diagnostics: readonly(diagnostics),
    events: readonly(events),
    conversationSyncing: readonly(conversationSyncing),
    conversationSyncError: readonly(conversationSyncError),
    messageSyncing: readonly(messageSyncing),
    messageOpening: readonly(messageOpening),
    messageSyncError: readonly(messageSyncError),
    messageHasMore: readonly(messageHasMore),
    loadingOlderMessages: readonly(loadingOlderMessages),
    sdkLab,
    labBusy: readonly(labBusy),
    labResult: readonly(labResult),
    totalUnread: readonly(totalUnread),
    activeLatestMessageId: readonly(activeLatestMessageId),
    initializeAndLogin,
    initBeforeSignIn,
    resumeSavedSession,
    hasSavedSession,
    syncHomeBeforeEnter,
    upsertUserProfiles,
    logout,
    reconnectNow,
    signInAgain,
    selectConversation,
    setConversationFilter,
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
    editMessageText,
    setMessagePinned,
    deleteMessageForSelf,
    recallMessageById,
    saveActiveDraft,
    clearConversationDraft,
    sendTyping,
    activeConversationTypingUsers,
    searchActiveMessages,
    runDispatch,
    syncActiveConversation,
    syncConversationsFromServer,
    refreshActiveChat,
    enterActiveConversation,
    setActiveTimelineAtBottom,
    loadOlderMessages,
    searchConversationsWithKeyword,
    refreshActivePeerPresence,
    deleteActiveConversation,
    runSessionDiagnostics,
    openPeerConversation,
    runConversationOperation,
    setConversationNotifyAll,
    runSyncOperation,
    runPresenceOperation,
    runMediaOperation,
    runCapabilityOperation,
    runConnectionOperation,
    runSessionOperation,
    runEventOperation,
    contentTypes: MessageContentType,
  };
}
