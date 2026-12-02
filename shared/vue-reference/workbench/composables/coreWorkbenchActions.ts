import type { Ref,ShallowRef } from "vue";
import { translateFlare } from "@flare-im/vue-ui/i18n";
import type {
  ConnectionStatus,
  Conversation,FlareImClient,Message
} from "@flare-im/sdk/web";
import {
  FlareSdkException
} from "@flare-im/sdk/web";

import {
  type ConversationRefreshOptions,
  type CoreDiagnosticsSnapshot,
  type LoginFormState,
  type MessageRefreshOptions,
  type SdkLabState,
  buildMessageDispatchParams,
  clearSavedSessionProfile,
  parseJsonParams,
  sdkEventSources,
  shouldRefreshTimelineAfterDispatch,
} from "./coreClientSupport";

export function createCoreWorkbenchActions({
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
  logout,
}: {
  client: FlareImClient;
  form: LoginFormState;
  sdkLab: SdkLabState;
  initialized: Ref<boolean, boolean>;
  loggedIn: Ref<boolean, boolean>;
  connectionStatus: ShallowRef<ConnectionStatus | null, ConnectionStatus | null>;
  currentUserId: Ref<string, string>;
  homeSyncReady: Ref<boolean, boolean>;
  activeConversationId: Ref<string, string>;
  messages: Ref<Message[]>;
  conversationSyncing: Ref<boolean, boolean>;
  conversationSyncError: Ref<string, string>;
  messageSyncing: Ref<boolean, boolean>;
  messageSyncError: Ref<string, string>;
  labResult: Ref<Record<string, unknown>, Record<string, unknown>>;
  activeLatestMessageId: Ref<string, string>;
  listConversations: (options?: { query?: string; includeArchived?: boolean; offset?: number; limit?: number; }) => Promise<readonly Conversation[]>;
  dispatchMessage: (op: string, params: Record<string, unknown>) => Promise<Record<string, unknown>>;
  refreshCoreDiagnostics: () => Promise<CoreDiagnosticsSnapshot>;
  markConversationRead: (conversationId: string) => Promise<number>;
  syncMessagesFromKnownCursor: (conversationId: string, limit?: number) => Promise<void>;
  syncConversationSummaries: () => Promise<void>;
  backfillVisibleConversationHistories: (reason: string) => Promise<void>;
  log: (label: string, detail?: string) => void;
  refreshDerivedState: () => void;
  resetMessageOpening: () => void;
  refreshConnectionStatus: () => Promise<void>;
  refreshConnectionStatusSafely: (reason: string) => Promise<void>;
  errorMessage: (error: unknown) => string;
  runLab: (operation: string, action: () => Promise<unknown>) => Promise<void>;
  refreshConversations: (options?: ConversationRefreshOptions) => Promise<void>;
  refreshMessages: (conversationId?: string, options?: MessageRefreshOptions) => Promise<void>;
  logout: () => Promise<void>;
}) {
  async function runDispatch(op = sdkLab.dispatchOp): Promise<void> {
    // 走 runLab：此前这里既不捕获异常也不管 labBusy，dispatchMessage 一旦 reject，
    // labResult 的赋值根本不会发生，异常直接冲出点击处理器变成 unhandled rejection。
    // 界面上于是完全没有反馈——结果面板停在上一次的输出，既没有报错也没有 loading，
    // 看起来就像"按钮没反应"。消息右键菜单里的标记等操作同样经由这里，一并失声。
    await runLab("message.dispatch", async () => {
      const messageIdValue = sdkLab.messageId || activeLatestMessageId.value;
      const params = buildMessageDispatchParams({
        conversationId: activeConversationId.value,
        messageId: messageIdValue,
        text: sdkLab.messageText,
        keyword: sdkLab.query,
        emoji: sdkLab.reaction,
        jsonParams: parseJsonParams(sdkLab.jsonParams),
      });
      const result = await dispatchMessage(op, params);
      if (shouldRefreshTimelineAfterDispatch(op)) {
        await refreshActiveChat();
      }
      return result as Record<string, unknown>;
    });
  }

  async function syncActiveConversation(): Promise<void> {
    conversationSyncing.value = true;
    conversationSyncError.value = "";
    try {
      if (activeConversationId.value) {
        await client.sync.syncConversation({ conversationId: activeConversationId.value });
        await syncMessagesFromKnownCursor(activeConversationId.value);
      }
      await refreshActiveChat();
      log("sync", activeConversationId.value || "all");
    } catch (error) {
      conversationSyncError.value = errorMessage(error);
      log("sync_failed", conversationSyncError.value);
      throw error;
    } finally {
      conversationSyncing.value = false;
    }
  }

  async function refreshActiveChat(): Promise<void> {
    await refreshConversations();
    await refreshMessages();
  }

  async function deleteActiveConversation(conversationId = activeConversationId.value): Promise<boolean> {
    if (!conversationId) return false;
    await client.conversations.deleteConversation({ conversationId });
    if (activeConversationId.value === conversationId) {
      activeConversationId.value = "";
      resetMessageOpening();
      refreshDerivedState();
      messages.value = [];
    }
    await refreshConversations();
    return true;
  }

  async function syncConversationsFromServer(): Promise<void> {
    conversationSyncing.value = true;
    conversationSyncError.value = "";
    try {
      await syncConversationSummaries();
      await refreshConversations();
      await backfillVisibleConversationHistories("manual_sync");
      if (activeConversationId.value) {
        await client.sync.syncConversation({ conversationId: activeConversationId.value });
        await syncMessagesFromKnownCursor(activeConversationId.value);
        await refreshMessages();
      }
      log("sync_conversations", activeConversationId.value || "list");
    } catch (error) {
      conversationSyncError.value = errorMessage(error);
      log("sync_failed", conversationSyncError.value);
      throw error;
    } finally {
      conversationSyncing.value = false;
    }
  }

  async function runConversationOperation(kind: string, conversationId = activeConversationId.value): Promise<void> {
    log("conversation_operation_start", `${kind}:${conversationId}`);
    if (kind === "mark_unread") {
      await client.conversations.markConversationUnread({ conversationId });
    } else if (kind === "mark_read") {
      await markConversationRead(conversationId);
    } else if (kind === "pin" || kind === "unpin") {
      await client.conversations.setConversationPinned({ conversationId, pinned: kind === "pin" });
    } else if (kind === "mute" || kind === "unmute") {
      await client.conversations.setConversationMuted({ conversationId, muted: kind === "mute" });
    } else if (kind === "archive" || kind === "unarchive") {
      await client.conversations.setConversationArchived({ conversationId, archived: kind === "archive" });
    } else if (kind === "clear_history") {
      await client.conversations.clearLocalChatHistory({ conversationId });
    } else if (kind === "draft") {
      await client.conversations.updateConversationDraft({ conversationId, draft: sdkLab.draft });
    } else if (kind === "delete") {
      await deleteActiveConversation(conversationId);
    } else {
      labResult.value = { conversations: await listConversations() };
    }
    await refreshConversations();
    // Metadata changes must not reopen the timeline and immediately mark it read.
    if ((kind === "clear_history" || kind === "mark_read") && activeConversationId.value === conversationId) {
      await refreshMessages();
    }
    log("conversation_operation_complete", `${kind}:${conversationId}`);
  }

  /**
   * 大群「接收全部消息通知」。核心先改本地会话，服务端没有收下时退回原值并抛错；无论成败都重读会话列表，
   * 界面跟着核心的值走。
   */
  async function setConversationNotifyAll(conversationId: string, enabled: boolean): Promise<void> {
    log("conversation_notify_all_start", `${enabled}:${conversationId}`);
    try {
      await client.conversations.setConversationNotifyAll({ conversationId, enabled });
    } finally {
      await refreshConversations();
    }
    log("conversation_notify_all_complete", `${enabled}:${conversationId}`);
  }

  async function runSyncOperation(kind: string): Promise<void> {
    if (kind === "read") {
      await markConversationRead(activeConversationId.value);
    } else if (kind === "messages") {
      messageSyncing.value = true;
      messageSyncError.value = "";
      try {
        await syncMessagesFromKnownCursor(activeConversationId.value);
      } catch (error) {
        messageSyncError.value = errorMessage(error);
        log("message_sync_failed", messageSyncError.value);
        throw error;
      } finally {
        messageSyncing.value = false;
      }
    } else {
      await client.sync.syncConversation({ conversationId: activeConversationId.value });
    }
    await refreshConversations();
    await refreshMessages();
  }

  async function runPresenceOperation(kind: string): Promise<void> {
    await runLab(`presence.${kind}`, async () => {
      const userIds = sdkLab.userIds.split(",").map((item) => item.trim()).filter(Boolean);
      if (kind === "get") {
        return await client.presence.getUserPresence({ userId: userIds[0] ?? form.userId });
      }
      if (kind === "subscribe") {
        await client.presence.subscribeUserPresence({ userIds });
        return { subscribed: userIds };
      }
      return await client.presence.batchGetUserPresence({ userIds });
    });
  }

  async function runMediaOperation(kind: string): Promise<void> {
    await runLab(`media.${kind}`, async () => {
      const params = parseJsonParams(sdkLab.jsonParams);
      if (kind === "clear") {
        await client.media.clearMediaCache();
        return { cleared: true };
      }
      if (kind === "upload_file" || kind === "upload_image" || kind === "upload_video") {
        const payload = {
          path: sdkLab.sourcePath,
          fileId: sdkLab.fileId,
          fileName: sdkLab.displayFileName,
          ...params,
        };
        if (kind === "upload_image") return await client.media.uploadImage(payload);
        if (kind === "upload_video") return await client.media.uploadVideo(payload);
        return await client.media.uploadFile(payload);
      }
      if (kind === "upload_bytes") {
        const bytes = new TextEncoder().encode(`Flare Web SDK Lab ${new Date().toISOString()}`);
        return await client.media.uploadBytes({
          bytes: Array.from(bytes),
          fileName: sdkLab.displayFileName,
          mimeType: "text/plain",
          ...params,
        });
      }
      if (kind === "delete_file") {
        return await client.media.deleteFile({
          fileId: sdkLab.fileId,
          hardDelete: Boolean(params.hardDelete),
          ...params,
        });
      }
      if (kind === "url") {
        return await client.media.getMediaUrl({ fileId: sdkLab.fileId, mediaUrl: sdkLab.mediaUrl });
      }
      if (kind === "temp_url") {
        return await client.media.getTempDownloadUrl({ fileId: sdkLab.fileId, expiresInSeconds: 900 });
      }
      if (kind === "resolve") {
        return await client.media.resolveMediaAccess({ fileId: sdkLab.fileId, mediaUrl: sdkLab.mediaUrl });
      }
      if (kind === "cache_remote") {
        return await client.media.cacheRemoteMedia({ fileId: sdkLab.fileId, mediaUrl: sdkLab.mediaUrl });
      }
      if (kind === "display_url") {
        return {
          displayUrl: await client.media.resolveDisplayUrl({ fileId: sdkLab.fileId, mediaUrl: sdkLab.mediaUrl }),
        };
      }
      if (kind === "set_root") {
        await client.media.setMediaCacheRoot({ root: sdkLab.mediaCacheRoot });
        return { cacheRoot: sdkLab.mediaCacheRoot };
      }
      if (kind === "set_max") {
        await client.media.setMediaCacheMaxBytes({ maxBytes: sdkLab.mediaCacheMaxBytes });
        return { maxBytes: sdkLab.mediaCacheMaxBytes };
      }
      if (kind === "download_subfolder") {
        await client.media.setUserDownloadSubfolder({ subfolder: sdkLab.downloadSubfolder });
        return await client.media.getUserDownloadSubfolder();
      }
      if (kind === "saved_path") {
        return await client.media.getUserDownloadSavedPath({ downloadKey: sdkLab.downloadKey, fileId: sdkLab.fileId });
      }
      if (kind === "delete_download") {
        await client.media.deleteUserDownloadRecord({ downloadKey: sdkLab.downloadKey, fileId: sdkLab.fileId });
        return { deleted: sdkLab.downloadKey || sdkLab.fileId };
      }
      if (kind === "cancel_download") {
        const cancelled = await client.media.cancelUserFileDownload({ downloadKey: sdkLab.downloadKey, fileId: sdkLab.fileId });
        return { cancelled };
      }
      if (kind === "download_file") {
        return await client.media.downloadFileToDownloads({
          downloadKey: sdkLab.downloadKey,
          fileId: sdkLab.fileId,
          displayFileName: sdkLab.displayFileName,
          sourcePath: sdkLab.sourcePath || undefined,
          sourceHttpUrl: sdkLab.sourceUrl || undefined,
          remoteFileId: sdkLab.remoteFileId || sdkLab.fileId || undefined,
          expiresIn: 900,
        });
      }
      if (kind === "stats") {
        return await client.media.getMediaCacheStats();
      }
      throw new FlareSdkException(
        "invalidParameter",
        `unsupported media operation: ${kind}`,
        "media.lab",
        { kind },
      );
    });
  }

  async function runCapabilityOperation(kind: string): Promise<void> {
    await runLab(`capability.${kind}`, async () => {
      if (kind === "list") {
        return await client.capabilities.listCapabilities({});
      }
      return await client.capabilities.dispatchCapability({
        operation: "web.echo",
        capability: sdkLab.capability,
        payload: parseJsonParams(sdkLab.jsonParams),
      });
    });
  }

  /**
   * The SDK Lab's connection and access probes. Network and foreground reports are not among them: the platform
   * lifecycle the SDK installs at init owns those.
   */
  async function runConnectionOperation(kind: string): Promise<void> {
    await runLab(`connection.${kind}`, async () => {
      if (kind === "reconnect_now") {
        await client.connection.reconnectNow();
        await refreshConnectionStatusSafely("lab.reconnect_now");
        return { reconnecting: true, status: connectionStatus.value };
      }
      if (kind === "disconnect") {
        await client.connection.disconnect();
        await refreshConnectionStatusSafely("lab.disconnect");
        return { disconnected: true, status: connectionStatus.value };
      }
      await refreshConnectionStatus();
      return { status: connectionStatus.value };
    });
  }

  /** The connection notice's "retry now": the core drops its backoff and tries at once. */
  async function reconnectNow(): Promise<void> {
    try {
      await client.connection.reconnectNow();
    } catch (error) {
      log("reconnect_now_failed", errorMessage(error));
    }
  }

  /**
   * The connection notice's "sign in again" (kicked, or the session expired): the local session ends even when the
   * server no longer accepts the logout, and the shell goes back to the sign-in page.
   */
  async function signInAgain(): Promise<void> {
    try {
      await logout();
    } catch (error) {
      log("logout_failed", errorMessage(error));
      clearSavedSessionProfile();
      loggedIn.value = false;
      homeSyncReady.value = false;
    }
  }

  async function runSessionOperation(kind: string): Promise<void> {
    await runLab(`session.${kind}`, async () => {
      if (kind === "runtime_health") {
        return { ...await client.diagnostics.getRuntimeHealth() };
      }
      if (kind === "heartbeat_interval") {
        return { ...await client.heartbeatEffectiveInterval() };
      }
      if (kind === "heartbeat_nat_timeout") {
        await client.setHeartbeatNatTimeout({
          natTimeoutSecs: sdkLab.heartbeatNatTimeoutSecs > 0 ? sdkLab.heartbeatNatTimeoutSecs : undefined,
        });
        return { ...await client.heartbeatEffectiveInterval() };
      }
      if (kind === "update_access_token") {
        // 客户端不再签发：这里只把登录页高级区里粘贴的 token 应用到核心（应用托管形态的演示）。
        const accessToken = String(form.token ?? "").trim();
        if (!accessToken) {
          throw new Error(translateFlare("login.tokenManagedByCore"));
        }
        await client.updateAccessToken({ accessToken, tenantId: form.tenantId });
        return { updated: true, tokenLength: accessToken.length };
      }
      if (kind === "current_user") {
        return await client.currentUserId();
      }
      if (kind === "session_active") {
        return {
          active: await client.sessionActive(),
          connected: await client.isConnected(),
        };
      }
      if (kind === "prepare") {
        // sdk.prepare：登录前预热（已 init 后可单独触发；LoginRequest = { userId, token }）。
        const prepareUserId = (currentUserId.value || form.userId).trim();
        await client.prepare({
          userId: prepareUserId,
          token: String(form.token ?? "").trim(),
        });
        return { prepared: true, userId: prepareUserId };
      }
      if (kind === "uninit") {
        // sdk.uninit：释放底层 runtime（破坏性，需重新 init/login）。
        await client.uninit();
        initialized.value = false;
        loggedIn.value = false;
        return { uninit: true };
      }
      if (kind === "hard_reset") {
        // sdk.hard_reset：进程级硬重置（清空本地状态）。
        await client.hardReset();
        initialized.value = false;
        loggedIn.value = false;
        return { hardReset: true };
      }
      if (kind === "send_no_oss") {
        // message.send_no_oss：不走 OSS 上传的直发（文本探针）。
        if (!activeConversationId.value) {
          throw new Error(translateFlare("error.openConversationBeforeSend"));
        }
        const draft = await client.messageBuilder.buildText({
          conversationId: activeConversationId.value,
          text: "send_no_oss lab probe",
        });
        const ack = await client.messages.sendMessageNoOss({ message: draft });
        return { sentNoOss: true, ack };
      }
      return await refreshCoreDiagnostics();
    });
  }

  async function runEventOperation(): Promise<void> {
    await runLab("events.subscribe", async () => await client.events.subscribeEvents({
      sources: [...sdkEventSources],
    }) as unknown as Record<string, unknown>);
  }


  return {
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
  };
}
