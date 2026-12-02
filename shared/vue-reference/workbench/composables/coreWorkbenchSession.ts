import type { Ref,ShallowRef } from "vue";
import { translateFlare } from "@flare-im/vue-ui/i18n";
import type {
  ConnectionStatus,
  Conversation,FlareImClient,MessageBuildCatalogEntry,SdkConfig
} from "@flare-im/sdk/web";
import { withTimeout } from "@flare-im/vue-ui/utils";

import {
  CORE_LOGIN_STEP_TIMEOUT_MS,
  CORE_LOGIN_TIMEOUT_MS,
  type CoreDiagnosticsSnapshot,
  type CoreSessionSnapshot,
  FULL_HISTORY_BACKFILL_MAX_ROUNDS,
  FULL_HISTORY_BACKFILL_SYNC_LIMIT,
  type HomeSyncProgress,
  LOGIN_SESSION_RESET_TIMEOUT_MS,
  type LoginFormState,
  type LoginIdentity,
  STARTUP_HOME_SYNC_TIMEOUT_MS,
  type SavedSessionProfile,
  type SdkRuntimeStatus,
  type UseFlareCoreClientOptions,
  clearSavedSessionProfile,
  loadSavedSessionProfile,
  normalizeLoginIdentityForSdk,
  persistSavedSessionProfile,
  sdkEventSources,
  sdkOperationTimeoutError,
} from "./coreClientSupport";

export function createCoreWorkbenchSession({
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
}: {
  defaultSdkRuntimeStatus: SdkRuntimeStatus;
  client: FlareImClient;
  form: LoginFormState;
  endpointConfigError: Ref<string, string>;
  initialized: Ref<boolean, boolean>;
  loggedIn: Ref<boolean, boolean>;
  busy: Ref<boolean, boolean>;
  connectionStatus: ShallowRef<ConnectionStatus | null, ConnectionStatus | null>;
  currentUserId: Ref<string, string>;
  sessionActive: Ref<boolean, boolean>;
  isConnected: Ref<boolean, boolean>;
  homeSyncing: Ref<boolean, boolean>;
  homeSyncReady: Ref<boolean, boolean>;
  homeSyncError: Ref<string, string>;
  sdkRuntimeStatus: Ref<SdkRuntimeStatus, SdkRuntimeStatus>;
  conversations: Ref<Conversation[]>;
  messageBuildCatalog: Ref<MessageBuildCatalogEntry[]>;
  refreshCoreDiagnostics: () => Promise<CoreDiagnosticsSnapshot>;
  refreshCoreMessageBuildCatalog: () => Promise<readonly MessageBuildCatalogEntry[]>;
  applyConversationListViewSnapshot: (snapshot: { conversations: readonly Conversation[]; totalUnread?: number; }) => void;
  openConversationListView: (reason: string) => Promise<void>;
  closeOpenViews: (reason: string) => Promise<void>;
  ensureActiveConversationSelection: () => void;
  log: (label: string, detail?: string) => void;
  nowMs: () => number;
  logDuration: (label: string, start: number) => void;
  refreshDerivedState: () => void;
  refreshConnectionStatusSafely: (reason: string) => Promise<void>;
  setHomeSyncProgress: (progress: HomeSyncProgress) => void;
  errorMessage: (error: unknown) => string;
  errorPayload: (error: unknown, operation: string) => Record<string, unknown>;
  isTokenRejectedError: (error: unknown) => boolean;
  isRuntimeUnavailableError: (error: unknown) => boolean;
  options: UseFlareCoreClientOptions;
}) {
  async function resetCoreSessionForLogin(): Promise<void> {
    await withTimeout(
      closeOpenViews("login_reset"),
      LOGIN_SESSION_RESET_TIMEOUT_MS,
      () => sdkOperationTimeoutError("login.reset_views", LOGIN_SESSION_RESET_TIMEOUT_MS),
    ).catch((error) => {
      log("login_reset_views_failed", errorMessage(error));
    });
    const logout = (client as FlareImClient & { logout?: () => Promise<void> }).logout;
    if (!logout) {
      log("login_logout_previous_skipped", "unsupported");
      return;
    }
    const hasActiveSession = loggedIn.value || sessionActive.value || await withTimeout(
      client.sessionActive(),
      LOGIN_SESSION_RESET_TIMEOUT_MS,
      () => sdkOperationTimeoutError("login.session_active_probe", LOGIN_SESSION_RESET_TIMEOUT_MS),
    ).catch((error) => {
      log("login_session_active_probe_failed", errorMessage(error));
      return false;
    });
    if (!hasActiveSession) {
      log("login_logout_previous_skipped", "inactive");
      return;
    }
    await withTimeout(
      Promise.resolve().then(() => logout.call(client)),
      LOGIN_SESSION_RESET_TIMEOUT_MS,
      () => sdkOperationTimeoutError("login.logout_previous", LOGIN_SESSION_RESET_TIMEOUT_MS),
    ).catch((error) => {
      log("login_logout_previous_failed", errorMessage(error));
    });
  }

  /**
   * The init request of one session: where to connect and the host's own settings come from the build
   * (`options.sdkConfig`), the tenant and data root from the sign-in. Two ways to authenticate: app-hosted, a
   * connect token the host already holds is used as it is; SDK-managed, without one the SDK issues the connect token
   * through the core API of the access point it is on and renews it before expiry. The client never signs tokens
   * itself (that would put the signing key in the browser).
   */
  function coreSdkConfig(request: { dataUrl: string; tenantId: string; token: string }) {
    const sdkConfig: SdkConfig = {
      ...options.sdkConfig(),
      dataUrl: request.dataUrl,
      tenantId: request.tenantId,
      ...(request.token ? {} : { auth: {} }),
    };
    return { environment: import.meta.env.DEV ? "development" : "production", sdkConfig };
  }
  let initBeforeSignInRun: Promise<boolean> | undefined;

  async function initForSignInPage(): Promise<boolean> {
    if (initialized.value) return true;
    if (endpointConfigError.value || hasSavedSession()) return false;
    try {
      await client.init(coreSdkConfig({ dataUrl: form.dataUrl, tenantId: form.tenantId, token: "" }));
      return true;
    } catch (error) {
      log("init_before_sign_in_failed", errorMessage(error));
      return false;
    }
  }

  /**
   * Initializes the SDK ahead of any sign-in, so the update center runs on the sign-in page too: where to connect is
   * the build's, and the tenant here is only the form's default. Answers whether the SDK is initialized; a sign-in
   * initializes again with its own tenant, and a saved session initializes on its way in.
   */
  function initBeforeSignIn(): Promise<boolean> {
    initBeforeSignInRun ??= initForSignInPage().then((ready) => {
      if (!ready) initBeforeSignInRun = undefined;
      return ready;
    });
    return initBeforeSignInRun;
  }

  async function initAndLoginCore(request: {
    dataUrl: string;
    tenantId: string;
    userId: string;
    token: string;
  }): Promise<{ session: CoreSessionSnapshot; diagnostics: CoreDiagnosticsSnapshot; messageBuildCatalog: readonly MessageBuildCatalogEntry[] }> {
    const token = request.token.trim();
    const sdkConfig = coreSdkConfig({ ...request, token });
    // The sign-in page's init must not land after this one and put the default tenant back.
    await initBeforeSignInRun;
    await resetCoreSessionForLogin();
    await withTimeout(
      client.init(sdkConfig),
      CORE_LOGIN_STEP_TIMEOUT_MS,
      () => sdkOperationTimeoutError("login.init", CORE_LOGIN_STEP_TIMEOUT_MS),
    );
    await withTimeout(
      client.events.subscribeEvents({ sources: [...sdkEventSources] }),
      CORE_LOGIN_STEP_TIMEOUT_MS,
      () => sdkOperationTimeoutError("login.subscribe_events", CORE_LOGIN_STEP_TIMEOUT_MS),
    );
    await withTimeout(
      client.login(token ? { userId: request.userId, token } : { userId: request.userId }),
      CORE_LOGIN_TIMEOUT_MS,
      () => sdkOperationTimeoutError("login.core", CORE_LOGIN_TIMEOUT_MS),
    );
    const [status, catalog, coreDiagnostics] = await withTimeout(
      Promise.all([
        client.connection.getStatus(),
        refreshCoreMessageBuildCatalog(),
        refreshCoreDiagnostics(),
      ]),
      CORE_LOGIN_STEP_TIMEOUT_MS,
      () => sdkOperationTimeoutError("login.diagnostics", CORE_LOGIN_STEP_TIMEOUT_MS),
    );
    return {
      session: {
        initialized: true,
        loggedIn: true,
        userId: request.userId,
        connectionStatus: status,
      },
      diagnostics: coreDiagnostics,
      messageBuildCatalog: catalog,
    };
  }

  async function initializeAndLogin(): Promise<void> {
    busy.value = true;
    const loginStartedAt = nowMs();
    homeSyncReady.value = false;
    homeSyncError.value = "";
    setHomeSyncProgress({
      step: "session",
      title: translateFlare("sync.connectTitle"),
      detail: translateFlare("sync.connectDetail"),
      percent: 8,
    });
    try {
      const tokenStartedAt = nowMs();
      const identity = applyLoginIdentity();
      logDuration("login_token_ready", tokenStartedAt);
      // 留空 = SDK 托管（核心签发并续期）；填了 = 应用托管（原样使用）。
      const token = String(form.token ?? "").trim();
      const coreLoginStartedAt = nowMs();
      // The protocol and the access point are the core's choice, per the build's access configuration.
      const snapshot = await initAndLoginCore({
        dataUrl: form.dataUrl,
        tenantId: identity.tenantId,
        userId: identity.userId,
        token,
      });
      logDuration("login_core_ready", coreLoginStartedAt);
      initialized.value = snapshot.session.initialized;
      loggedIn.value = snapshot.session.loggedIn;
      connectionStatus.value = snapshot.session.connectionStatus;
      currentUserId.value = snapshot.session.userId ?? identity.userId;
      sessionActive.value = Boolean(snapshot.diagnostics?.sessionActive);
      isConnected.value = Boolean(snapshot.diagnostics?.isConnected);
      sdkRuntimeStatus.value = defaultSdkRuntimeStatus;
      messageBuildCatalog.value = [...snapshot.messageBuildCatalog];
      setHomeSyncProgress({
        step: "session",
        title: translateFlare("sync.sessionReadyTitle"),
        detail: translateFlare("sync.sessionReadyDetail"),
        percent: 18,
      });
      persistSavedSessionProfile(savedSessionProfileFromForm(identity, token));
      log("login", `${identity.userId} connected`);
      logDuration("login_route_ready", loginStartedAt);
    } catch (error) {
      loggedIn.value = false;
      homeSyncReady.value = false;
      sdkRuntimeStatus.value = isRuntimeUnavailableError(error)
        ? "browser-unavailable"
        : defaultSdkRuntimeStatus;
      const detail = errorMessage(error);
      errorPayload(error, "sdk.login");
      log("login_failed", detail);
      if (isTokenRejectedError(error)) {
        // 网关拒掉了本地签发的 token：密钥/签发者与服务端不一致或已过期。
        // 原始错误是一长串 connect failed primary=... 的传输层描述，对用户没有意义。
        throw new Error(translateFlare("login.tokenRejected"), { cause: error });
      }
      throw error;
    } finally {
      busy.value = false;
    }
  }

  function savedSessionProfileFromForm(identity: LoginIdentity, token: string): SavedSessionProfile {
    return {
      userId: identity.userId,
      tenantId: identity.tenantId,
      token,
      dataUrl: form.dataUrl,
      savedAtMs: Date.now(),
    };
  }

  function applySavedSessionToForm(profile: SavedSessionProfile): void {
    form.userId = profile.userId;
    form.tenantId = profile.tenantId;
    form.token = profile.token;
    if (profile.dataUrl) form.dataUrl = profile.dataUrl;
  }

  function hasSavedSession(): boolean {
    return loadSavedSessionProfile() !== undefined;
  }

  let sessionResumeInFlight: Promise<boolean> | undefined;

  /**
   * 热启动路径：本地库直出首屏（prepare + bootstrapStartupHome，不等网络），
   * 连接与增量同步在后台补齐。成功返回 true 时 UI 可直接进入工作台。
   */
  function resumeSavedSession(): Promise<boolean> {
    if (loggedIn.value) return Promise.resolve(true);
    sessionResumeInFlight ??= resumeSavedSessionInner().finally(() => {
      sessionResumeInFlight = undefined;
    });
    return sessionResumeInFlight;
  }

  async function resumeSavedSessionInner(): Promise<boolean> {
    const profile = loadSavedSessionProfile();
    if (!profile) return false;
    const resumeStartedAt = nowMs();
    busy.value = true;
    setHomeSyncProgress({
      step: "session",
      title: translateFlare("sync.restoreTitle"),
      detail: translateFlare("sync.restoreDetail"),
      percent: 30,
    });
    try {
      applySavedSessionToForm(profile);
      // SDK 托管会话(空 token)热恢复同样交给 SDK 签发,与登录路径 initAndLoginCore 一致。
      await client.init(coreSdkConfig({ dataUrl: form.dataUrl, tenantId: profile.tenantId, token: profile.token }));
      await client.events.subscribeEvents({ sources: [...sdkEventSources] });
      await withTimeout(
        client.prepare({ userId: profile.userId, token: profile.token }),
        CORE_LOGIN_STEP_TIMEOUT_MS,
        () => sdkOperationTimeoutError("login.prepare", CORE_LOGIN_STEP_TIMEOUT_MS),
      );
      initialized.value = true;
      loggedIn.value = true;
      currentUserId.value = profile.userId;
      sdkRuntimeStatus.value = defaultSdkRuntimeStatus;
      // T0 本地水合：后台收敛等 connect 成功后再启动，避免离线时空转
      const startupHome = await withTimeout(
        client.sync.bootstrapStartupHome({
          conversationLimit: 100,
          startBackgroundConvergence: false,
          backfillVisibleHistories: false,
          historyBackfillLimit: FULL_HISTORY_BACKFILL_SYNC_LIMIT,
          historyBackfillMaxPagesPerConversation: FULL_HISTORY_BACKFILL_MAX_ROUNDS,
          historyBackfillMaxConversations: 100,
        }),
        STARTUP_HOME_SYNC_TIMEOUT_MS,
        () => sdkOperationTimeoutError("sync.bootstrap_startup_home", STARTUP_HOME_SYNC_TIMEOUT_MS),
      );
      applyConversationListViewSnapshot(startupHome.snapshot);
      await openConversationListView("hot_resume");
      ensureActiveConversationSelection();
      refreshDerivedState();
      homeSyncReady.value = true;
      setHomeSyncProgress({
        step: "ready",
        title: translateFlare("sync.localReadyTitle"),
        detail: translateFlare("sync.localReadyDetail"),
        percent: 100,
      });
      log("session_resume_local_ready", `${conversations.value.length} conversations`);
      logDuration("session_resume_local_ready", resumeStartedAt);
      void connectResumedSessionInBackground(profile);
      return true;
    } catch (error) {
      log("session_resume_failed", errorMessage(error));
      clearSavedSessionProfile();
      loggedIn.value = false;
      homeSyncReady.value = false;
      setHomeSyncProgress({
        step: "idle",
        title: translateFlare("sync.prepareTitle"),
        detail: translateFlare("sync.prepareDetail"),
        percent: 0,
      });
      return false;
    } finally {
      busy.value = false;
    }
  }

  async function connectResumedSessionInBackground(profile: SavedSessionProfile): Promise<void> {
    const connectStartedAt = nowMs();
    try {
      try {
        await client.connect(
          profile.token ? { userId: profile.userId, token: profile.token } : { userId: profile.userId },
        );
      } catch (error) {
        // A failure the link recovers from by itself (offline, timeouts, overload) is not an error here: the SDK
        // keeps the session and `connection://status` says how it goes. What is left is final, such as a rejected
        // token. A saved app-hosted token may have expired or been revoked: connect without it, the SDK issues one.
        if (!profile.token) throw error;
        log("session_resume_connect_retry", errorMessage(error));
        await client.connect({ userId: profile.userId });
        form.token = "";
        persistSavedSessionProfile(
          savedSessionProfileFromForm(
            { userId: profile.userId, tenantId: profile.tenantId },
            "",
          ),
        );
      }
      isConnected.value = true;
      sessionActive.value = true;
      await refreshConnectionStatusSafely("session_resume");
      logDuration("session_resume_connected", connectStartedAt);
      // 连接建立后启动前台收敛，把离线期间的增量补齐（core 内部静默去重）
      void client.sync.bootstrapStartupHome({
        conversationLimit: 100,
        startBackgroundConvergence: true,
        backfillVisibleHistories: false,
        historyBackfillLimit: FULL_HISTORY_BACKFILL_SYNC_LIMIT,
        historyBackfillMaxPagesPerConversation: FULL_HISTORY_BACKFILL_MAX_ROUNDS,
        historyBackfillMaxConversations: 100,
      }).then((startupHome) => {
        applyConversationListViewSnapshot(startupHome.snapshot);
        refreshDerivedState();
      }).catch((error) => {
        log("session_resume_convergence_failed", errorMessage(error));
      });
      try {
        messageBuildCatalog.value = [...await refreshCoreMessageBuildCatalog()];
      } catch (error) {
        log("session_resume_catalog_failed", errorMessage(error));
      }
    } catch (error) {
      // Not a sign-out either: the local view stays readable and the connection notice follows
      // `connection://status`, which offers signing in again when the session is over.
      log("session_resume_connect_failed", errorMessage(error));
      await refreshConnectionStatusSafely("session_resume_connect_failed");
    }
  }

  async function syncHomeBeforeEnter(): Promise<void> {
    if (!loggedIn.value) {
      throw new Error(translateFlare("error.loginBeforeSync"));
    }
    if (homeSyncReady.value && conversations.value.length) {
      return;
    }
    homeSyncing.value = true;
    homeSyncError.value = "";
    const syncStartedAt = nowMs();
    try {
      setHomeSyncProgress({
        step: "session",
        title: translateFlare("sync.checkTitle"),
        detail: translateFlare("sync.checkDetail"),
        percent: 20,
      });
      await refreshConnectionStatusSafely("home_sync");
      setHomeSyncProgress({
        step: "conversations",
        title: translateFlare("sync.syncTitle"),
        detail: translateFlare("sync.syncDetail"),
        percent: 45,
      });
      const startupHome = await withTimeout(
        Promise.resolve().then(() => client.sync.bootstrapStartupHome({
          conversationLimit: 100,
          startBackgroundConvergence: true,
          backfillVisibleHistories: false,
          historyBackfillLimit: FULL_HISTORY_BACKFILL_SYNC_LIMIT,
          historyBackfillMaxPagesPerConversation: FULL_HISTORY_BACKFILL_MAX_ROUNDS,
          historyBackfillMaxConversations: 100,
        })),
        STARTUP_HOME_SYNC_TIMEOUT_MS,
        () => sdkOperationTimeoutError("sync.bootstrap_startup_home", STARTUP_HOME_SYNC_TIMEOUT_MS),
      );
      setHomeSyncProgress({
        step: "unread",
        title: translateFlare("sync.applyTitle"),
        detail: translateFlare("sync.applyDetail"),
        percent: 70,
      });
      applyConversationListViewSnapshot(startupHome.snapshot);
      await openConversationListView("home_sync");
      ensureActiveConversationSelection();
      refreshDerivedState();
      if (startupHome.degradedReason) {
        log("home_startup_sync_degraded", startupHome.degradedReason);
      }
      setHomeSyncProgress({
        step: "preview",
        title: translateFlare("sync.previewTitle"),
        detail: startupHome.backgroundConvergenceStarted
          ? translateFlare("sync.previewDetailBackground")
          : translateFlare("sync.previewDetail"),
        percent: 90,
      });
      homeSyncReady.value = true;
      setHomeSyncProgress({
        step: "ready",
        title: translateFlare("sync.doneTitle"),
        detail: translateFlare("sync.doneDetail"),
        percent: 100,
      });
      log("home_sync_ready", `${conversations.value.length} conversations`);
      logDuration("home_sync_ready", syncStartedAt);
    } catch (error) {
      homeSyncReady.value = false;
      homeSyncError.value = errorMessage(error);
      setHomeSyncProgress({
        step: "failed",
        title: translateFlare("sync.failedTitle"),
        detail: homeSyncError.value || translateFlare("sync.failedDetail"),
        percent: 100,
      });
      log("home_sync_failed", homeSyncError.value);
      throw error;
    } finally {
      homeSyncing.value = false;
    }
  }

  function applyLoginIdentity(): LoginIdentity {
    const identity = normalizeLoginIdentityForSdk(form);
    form.userId = identity.userId;
    form.tenantId = identity.tenantId;
    return identity;
  }

  /**
   * 业务端推送用户资料(名称/头像)到本地身份缓存。读路径(消息/会话)批量 join 缓存渲染
   * 当前身份;缓存 miss 回退消息内嵌的发送时快照。业务同步好友/用户/群有变化时调用。
   */
  async function upsertUserProfiles(
    profiles: Array<{ userId: string; nickname?: string; avatarUrl?: string }>,
  ): Promise<void> {
    const sanitized = profiles
      .map((p) => ({
        userId: String(p.userId ?? "").trim(),
        nickname: String(p.nickname ?? ""),
        avatarUrl: String(p.avatarUrl ?? ""),
      }))
      .filter((p) => p.userId.length > 0);
    if (sanitized.length === 0) return;
    await client.user.upsertUserProfiles({ profiles: sanitized });
    log("user", `upsert_profiles:${sanitized.length}`);
  }

  // DEV-only 调试钩子:便于在浏览器/E2E 中验证身份缓存写入口(生产构建不挂载)。
  if (typeof window !== "undefined" && import.meta.env?.DEV) {
    (window as unknown as Record<string, unknown>).__flareUpsertUserProfiles =
      upsertUserProfiles;
  }


  return {
    initBeforeSignIn,
    initializeAndLogin,
    hasSavedSession,
    resumeSavedSession,
    syncHomeBeforeEnter,
    upsertUserProfiles,
  };
}
