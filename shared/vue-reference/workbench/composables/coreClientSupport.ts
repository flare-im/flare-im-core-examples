import type {
  ConnectionStatus,CurrentUserIdResponse,
  DataRootResponse,
  FfiContractVersion,FlareImClient,MediaSource,Message,MessageContent,
  MessageSendCallback,RuntimeHealthResponse,
  SdkConfig,
  SdkVersion,ViewUpdate
} from "@flare-im/sdk/web";
import {
  MediaSourceKind,
  MessageBuildOp,
  MessageContentType
} from "@flare-im/sdk/web";


/**
 * What the sign-in page collects. Where to connect is not here: it is the build's access configuration
 * (`UseFlareCoreClientOptions.sdkConfig`).
 */
export interface LoginFormState {
  userId: string;
  /** A connect token the host already holds (app-hosted); empty lets the SDK issue and renew one (SDK-managed). */
  token: string;
  dataUrl: string;
  appId: string;
}

export type SdkRuntimeStatus = "browser-wasm" | "browser-unavailable" | "tauri-native" | "electron-native" | "uni-native";

export interface LoginIdentity {
  userId: string;
  appId: string;
}

export interface RuntimeEventLogItem {
  id: number;
  label: string;
  detail: string;
  at: number;
}

export interface HomeSyncProgress {
  step: "idle" | "session" | "conversations" | "unread" | "history" | "preview" | "ready" | "failed";
  title: string;
  detail: string;
  percent: number;
}

export interface SdkLabState {
  buildOp: string;
  dispatchOp: string;
  messageText: string;
  messageId: string;
  query: string;
  peerUserId: string;
  userIds: string;
  fileId: string;
  reaction: string;
  capability: string;
  mediaUrl: string;
  mediaCacheRoot: string;
  mediaCacheMaxBytes: number;
  downloadSubfolder: string;
  downloadKey: string;
  displayFileName: string;
  sourcePath: string;
  sourceUrl: string;
  remoteFileId: string;
  heartbeatNatTimeoutSecs: number;
  tokenTtlSecs: number;
  draft: string;
  jsonParams: string;
}

export type ConversationFilter = "all" | "unread" | "mention" | "pinned" | "muted" | "archived" | "draft";
export type ConversationRefreshOptions = { silent?: boolean };
export type MessageRefreshOptions = { silent?: boolean };
export type LoadOlderMessagesOptions = { force?: boolean; limit?: number };

export type BuildAndSendMessageRequest = {
  conversationId: string;
  op: MessageBuildOp | string;
  params?: Record<string, unknown>;
  callback?: MessageSendCallback;
};

export type CoreSessionSnapshot = {
  initialized: boolean;
  loggedIn: boolean;
  userId: string;
  connectionStatus: ConnectionStatus;
};

export type CoreDiagnosticsSnapshot = {
  sdkVersion: SdkVersion;
  ffiContract: FfiContractVersion;
  dataRoot: DataRootResponse;
  runtimeHealth: RuntimeHealthResponse;
  currentUser: CurrentUserIdResponse;
  sessionActive: boolean;
  isConnected: boolean;
  connectionStatus: ConnectionStatus;
};

export type ViewDeltaPayload = NonNullable<ViewUpdate["delta"]>;
export type ViewDeltaOperation = NonNullable<ViewDeltaPayload["ops"]>[number];

export interface ConversationFilterState {
  filter: ConversationFilter;
  includeArchived: boolean;
  conversationType: string;
}

// 会话打开/翻页一次取多少条。开窗越小，打开时主线程上的 WASM 取数(IndexedDB 读+protobuf 解码)
// 与 Vue 渲染(每条 MessageBubble ~4ms)成正比越少 → 打开更流畅(符合"首屏 <200ms"预算)。
// 更早的历史按需经 load-older(已验证可用)增量补齐,不丢可回溯性。
export const MESSAGE_PAGE_SIZE = 40;
// 单次回填读多少条。这个值决定了用户发送的**最坏等待**：桥接层已把后台读降级到
// 交互操作之后，但正在执行的那一次不会被打断，所以发送最多要等一次回填读完。
//
// 实测单次耗时与条数大致成正比（~96 条约 600ms，即 ~6ms/条：IndexedDB 读 +
// protobuf 解码 + 视图装配）。所以把**单次**切小、页数相应加大，总量不变而
// 最坏等待成比例下降 —— 200→100 时上屏 635→362ms（同期还降级了 mark_read）。
export const INITIAL_HISTORY_REPAIR_SYNC_LIMIT = 50;
// 打开会话时最多同步补几页历史。总量 = 页数 × 单页，目标 200 条左右：
// 够撑起滚动，再往前交给 load-older 懒加载。
//
// 原值 8 页 × 200 = 最多 1600 条。WASM 的 invoke 是单槽 FIFO，这些批量读把链子
// 占满，用户开完会话的第一次发送只能排队：实测 Enter→上屏 1299ms，
// 而链子空闲时同样的发送只要 52ms。
//
// 现在拆成「页数多、单页小」：总量不变，但**单次**耗时短，而单次耗时正是
// 用户发送的最坏等待（正在执行的调用不会被打断）。
export const INITIAL_HISTORY_REPAIR_MAX_PAGES = 4;
export const FULL_HISTORY_BACKFILL_SYNC_LIMIT = 500;
export const FULL_HISTORY_BACKFILL_MAX_PAGES_PER_CALL = 2;
export const FULL_HISTORY_BACKFILL_MAX_ROUNDS = 128;
export const HISTORY_BACKFILL_CONVERSATION_TIMEOUT_MS = 30_000;
export const REALTIME_SAFETY_POLL_INTERVAL_MS = 12_000;
export const REALTIME_SAFETY_POLL_BACKOFF_BASE_MS = 8_000;
export const REALTIME_SAFETY_POLL_BACKOFF_MAX_MS = 60_000;
export const REALTIME_SAFETY_POLL_AFTER_SEND_QUIET_MS = 30_000;
export const INCOMING_CONVERSATION_REFRESH_DEBOUNCE_MS = 120;

export interface UseFlareCoreClientOptions {
  /** Host-provided client factory (e.g. web WASM bridge). */
  createClient: () => FlareImClient;
  /** Host environment record (e.g. Vite `import.meta.env`): sign-in defaults only, never an address. */
  env?: Record<string, string | undefined>;
  /**
   * The SDK configuration this build connects with: the access configuration (signed seed or development
   * endpoints) and the host's own settings such as a private CA. Throws when the build has none; the sign-in page
   * then says so and offers no sign-in.
   */
  sdkConfig: () => SdkConfig;
  /** Host runtime label for diagnostics and login status. */
  runtimeStatus?: SdkRuntimeStatus;
}

/**
 * 归档筛选的取舍：只保留已归档的会话。
 *
 * SDK 侧只有 `includeArchived`，语义是"额外带上归档会话"而不是"只要归档会话"。
 * 拿它当归档筛选用，列表会原样返回全部——筛选看起来生效了（高亮切了），
 * 内容却一条没少。没有 archivedOnly 查询可用，只能取回后自己收窄。
 */
export function keepArchivedConversations<T extends { isArchived?: boolean }>(
  conversations: readonly T[],
): T[] {
  return conversations.filter((conversation) => Boolean(conversation.isArchived));
}

export function readLoginEnvText(value: string | undefined, fallback: string): string {
  const normalized = String(value ?? "").trim();
  return normalized || fallback;
}

export function normalizeLoginIdentityForSdk(input: Pick<LoginFormState, "userId" | "appId">): LoginIdentity {
  const userId = String(input.userId ?? "").trim();
  if (!userId) {
    throw new Error("userId is required");
  }
  const appId = String(input.appId ?? "").trim() || "0";
  return { userId, appId };
}

export function presenceStatusFromCoreDto(input: unknown): string {
  const status = readStringField(input, "status");
  if (status) return status;
  const isOnline = readBooleanField(input, "isOnline");
  if (isOnline !== undefined) return isOnline ? "online" : "offline";
  return "offline";
}

function readStringField(input: unknown, field: string): string {
  if (!input || typeof input !== "object") return "";
  const value = (input as Record<string, unknown>)[field];
  return typeof value === "string" ? value.trim() : "";
}

function readBooleanField(input: unknown, field: string): boolean | undefined {
  if (!input || typeof input !== "object") return undefined;
  const value = (input as Record<string, unknown>)[field];
  return typeof value === "boolean" ? value : undefined;
}

export function makeFormDefaults(env: Record<string, string | undefined>): LoginFormState {
  return {
    userId: readLoginEnvText(env.VITE_FLARE_USER_ID, ""),
    token: "",
    dataUrl: readLoginEnvText(env.VITE_FLARE_DATA_URL, ""),
    appId: readLoginEnvText(env.VITE_FLARE_APP_ID, "0"),
  };
}

/**
 * 热启动会话档案：登录成功后持久化，下次启动免登录直接
 * prepare(本地库) → 本地出图 → 后台 connect，实现秒级热启动。
 * 示例应用用 localStorage 存 dev token；生产应用应换安全存储。
 */
export interface SavedSessionProfile {
  userId: string;
  appId: string;
  /** Empty for an SDK-managed session: the SDK issues a new connect token when it resumes. */
  token: string;
  dataUrl: string;
  savedAtMs: number;
}

const SAVED_SESSION_STORAGE_KEY = "flare-core:saved-session:v1";

function savedSessionStorage(): Storage | undefined {
  try {
    if (typeof window !== "undefined" && window.localStorage) {
      return window.localStorage;
    }
  } catch {
    // storage 被禁用（隐私模式等）时静默降级为无热启动
  }
  return undefined;
}

export function loadSavedSessionProfile(): SavedSessionProfile | undefined {
  const storage = savedSessionStorage();
  if (!storage) return undefined;
  try {
    const raw = storage.getItem(SAVED_SESSION_STORAGE_KEY);
    if (!raw) return undefined;
    const parsed = JSON.parse(raw) as Partial<SavedSessionProfile>;
    const userId = String(parsed.userId ?? "").trim();
    // SDK 托管登录(只输 user id)存下的 token 恒为空:恢复时由 SDK 重新签发,所以空 token 照样热启动。
    // 连到哪里不在档案里:那是构建期的接入配置。
    if (!userId) return undefined;
    return {
      userId,
      appId: String(parsed.appId ?? "").trim() || "0",
      token: String(parsed.token ?? "").trim(),
      dataUrl: String(parsed.dataUrl ?? "").trim(),
      savedAtMs: Number(parsed.savedAtMs) || 0,
    };
  } catch {
    return undefined;
  }
}

export function persistSavedSessionProfile(profile: SavedSessionProfile): void {
  const storage = savedSessionStorage();
  if (!storage) return;
  try {
    storage.setItem(SAVED_SESSION_STORAGE_KEY, JSON.stringify(profile));
  } catch {
    // 配额满等写失败只影响下次热启动，不影响本次会话
  }
}

export function clearSavedSessionProfile(): void {
  const storage = savedSessionStorage();
  if (!storage) return;
  try {
    storage.removeItem(SAVED_SESSION_STORAGE_KEY);
  } catch {
    // 与写失败同理
  }
}

export const sdkLabDefaults: SdkLabState = {
  buildOp: "create_text",
  dispatchOp: "search",
  messageText: "",
  messageId: "",
  query: "",
  peerUserId: "",
  userIds: "",
  fileId: "",
  reaction: "👍",
  capability: "",
  mediaUrl: "",
  mediaCacheRoot: "memory://flare-core-web-app/media-cache",
  mediaCacheMaxBytes: 134217728,
  downloadSubfolder: "flare-im",
  downloadKey: "",
  displayFileName: "",
  sourcePath: "",
  sourceUrl: "",
  remoteFileId: "",
  heartbeatNatTimeoutSecs: 60,
  tokenTtlSecs: 3600,
  draft: "",
  jsonParams: "{}",
};

export const sdkEventSources = [
  "lifecycle",
  "connection",
  "access",
  "update",
  "message",
  "conversation",
  "sync",
  "presence",
  "media",
  "capability",
  "view",
] as const;

export const messageDispatchOptions = [
  { label: "Search", value: "search" },
  { label: "Search In Conversation", value: "search_in_conversation" },
  { label: "Get", value: "get" },
  { label: "Get Raw", value: "get_raw" },
  { label: "Edit Text", value: "edit_text_by_message_id" },
  { label: "Edit Rich Doc", value: "edit_rich_doc_by_message_id" },
  { label: "Delete Self", value: "delete_for_self" },
  { label: "Delete Everyone", value: "delete_for_everyone" },
  { label: "Add Reaction", value: "add_reaction" },
  { label: "Remove Reaction", value: "remove_reaction" },
  { label: "Pin Message", value: "pin_by_message_id" },
  { label: "Unpin Message", value: "unpin_by_message_id" },
  { label: "Mark Important", value: "mark_by_message_id" },
  { label: "Mark With Color", value: "mark_with_color" },
  { label: "Unmark", value: "unmark_by_message_id" },
  { label: "Typing", value: "typing" },
  { label: "Mark Read", value: "mark_read" },
  { label: "Mark Read And Burn", value: "mark_read_and_burn" },
];


const timelineRefreshingDispatchOps = new Set([
  "edit_text_by_message_id",
  "edit_rich_doc_by_message_id",
  "delete_for_self",
  "delete_for_everyone",
  "add_reaction",
  "remove_reaction",
  "pin_by_message_id",
  "unpin_by_message_id",
  "mark_by_message_id",
  "mark_with_color",
  "unmark_by_message_id",
  "mark_read",
  "mark_read_and_burn",
]);

export function shouldRefreshTimelineAfterDispatch(op: string): boolean {
  return timelineRefreshingDispatchOps.has(op);
}

/** proto `MarkType`：0=UNSPECIFIED, 1=IMPORTANT, 2=TODO, 3=DONE, 4=CUSTOM。 */
export const MARK_TYPE_IMPORTANT = 1;

/** 标记默认色。核心侧要求 color 非空字符串，调用方不关心颜色时用它兜底。 */
export const DEFAULT_MARK_COLOR = "#F5A623";

export function buildMessageDispatchParams(input: {
  conversationId: string;
  messageId: string;
  text?: string;
  keyword?: string;
  emoji?: string;
  markType?: number;
  color?: string;
  jsonParams?: Record<string, unknown>;
}): Record<string, unknown> {
  return {
    conversationId: input.conversationId,
    messageId: input.messageId,
    clientMsgId: input.messageId,
    text: input.text ?? "",
    keyword: input.keyword ?? "",
    emoji: input.emoji ?? "",
    // 标记类操作的契约是 messageId + markType(i32) + color(string)，
    // 见 bindings/shared 的 mark_by_message_id 分支。此前这里两个都不产出，
    // 只能靠 SDK Lab 的自由 JSON 补，于是消息右键菜单里的"标记"必然失败，
    // 报 INVALID_PARAMETER。markType 走 json_i32，写成字符串同样会被拒。
    markType: input.markType ?? MARK_TYPE_IMPORTANT,
    color: input.color ?? DEFAULT_MARK_COLOR,
    ...(input.jsonParams ?? {}),
  };
}

export function parseJsonParams(source: string): Record<string, unknown> {
  const raw = source.trim();
  if (!raw) return {};
  try {
    const value = JSON.parse(raw);
    return value && typeof value === "object" && !Array.isArray(value) ? value : {};
  } catch (error) {
    const detail = error instanceof Error ? error.message : String(error);
    throw new Error(`jsonParams must be a valid JSON object: ${detail}`);
  }
}

function asRecord(value: unknown): Record<string, unknown> {
  return value && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown>
    : {};
}

const devTokenDefaults = {
  issuer: "flare-im-core",
  ttlSecs: 3600,
};

// Bound how long the workbench observes delivery when the SDK emits no terminal event.
export const SEND_PENDING_SAFETY_MS = 90_000;
export const STARTUP_HOME_SYNC_TIMEOUT_MS = 8_000;
export const SYNC_CONVERSATION_SUMMARIES_TIMEOUT_MS = 8_000;
export const CONVERSATION_LIST_VIEW_OPEN_TIMEOUT_MS = 8_000;
export const LOGIN_SESSION_RESET_TIMEOUT_MS = 3_000;
// 冷启动登录的绝大部分时间是取 WASM，而不是登录本身。
//
// bridge 的 ensureRuntime 是懒初始化：首个 invoke 触发下载 4.7MB（gzip 后
// 1.55MB）的 wasm，这段时间全记在 login.init 名下。实测把它拆开看：
//   链路 ~40KB/s 时，wasm 单独就要 34s，login.init 之外的部分不到 1s。
// 也就是说这个死线量的是**用户网速**，不是服务端或客户端的处理耗时。
//
// 8s 的旧值只够 200KB/s 以上的链路。慢一点就随机失败，而失败时客户端一个
// 网络包都没发出去（连接建立在 wasm 之后），表象是「服务端不可达」，
// 真因是自己的死线先到期 —— 这个误导性极强，排查时绕了很久。
//
// 不要用「先热身再登录」绕开：init 前可用的操作有限，拿 diagnostics 去热
// 会一直等到 client.init() 返回，而 init 排在热身之后，直接自锁
// （实测总耗时从 9.1s 恶化到 33.5s）。
export const CORE_LOGIN_STEP_TIMEOUT_MS = 30_000;
export const CORE_LOGIN_TIMEOUT_MS = 120_000;
export const TIMELINE_OPEN_TIMEOUT_MS = 10_000;
export const MESSAGE_SYNC_TIMEOUT_MS = 12_000;

export function sdkOperationTimeoutError(operation: string, timeoutMs: number): Error {
  const error = new Error(`${operation} timed out after ${timeoutMs}ms`);
  (error as Error & { code?: string; operation?: string }).code = "timeout";
  (error as Error & { code?: string; operation?: string }).operation = operation;
  return error;
}

export function requiredStringParam(source: Record<string, unknown>, key: string): string {
  const value = source[key];
  if (typeof value === "string" && value.trim()) return value;
  throw new Error(`${key} is required`);
}

/** A `{kind, value}` media source: `uploaded`, or a local `path` / `uri` / `blob` that `send` uploads. */
export function mediaSourceParam(source: Record<string, unknown>, key: string): MediaSource {
  const value = recordParam(source, key);
  const kind = Object.values(MediaSourceKind).find((candidate) => candidate === value.kind);
  if (!kind || typeof value.value !== "string" || !value.value.trim()) throw new Error(`${key} is required`);
  return { kind, value: value.value };
}

/** A list of media sources, each as {@link mediaSourceParam} reads one; absent reads as none. */
export function mediaSourceListParam(source: Record<string, unknown>, key: string): MediaSource[] {
  const value = source[key];
  return Array.isArray(value) ? value.map((item) => mediaSourceParam({ item }, "item")) : [];
}

export function optionalStringParam(source: Record<string, unknown>, key: string): string | undefined {
  const value = source[key];
  return typeof value === "string" && value.trim() ? value : undefined;
}

export function recordParam(source: Record<string, unknown>, key: string): Record<string, unknown> {
  const value = source[key];
  return value && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown>
    : {};
}

export function optionalRecordParam<T extends object>(source: Record<string, unknown>, key: string): T | undefined {
  const value = recordParam(source, key);
  return Object.keys(value).length ? value as T : undefined;
}

export function requiredNumberParam(source: Record<string, unknown>, key: string): number {
  const value = Number(source[key]);
  if (Number.isFinite(value)) return value;
  throw new Error(`${key} is required`);
}

export function stringListParam(source: Record<string, unknown>, key: string): string[] {
  const value = source[key];
  if (!Array.isArray(value)) return [];
  return value.map((item) => String(item).trim()).filter(Boolean);
}

function stringMapParam(source: Record<string, unknown>, key: string): Record<string, string> | undefined {
  const value = recordParam(source, key);
  const entries = Object.entries(value)
    .map(([entryKey, entryValue]) => [entryKey, String(entryValue ?? "").trim()] as const)
    .filter(([, entryValue]) => entryValue);
  return entries.length ? Object.fromEntries(entries) : undefined;
}

export function messageContentParam(source: Record<string, unknown>, key: string): MessageContent {
  const value = source[key];
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new Error(`${key} is required`);
  }
  const content = value as Partial<MessageContent>;
  if (!content.contentType || !Object.values(MessageContentType).includes(content.contentType as MessageContentType)) {
    throw new Error(`${key}.contentType is invalid`);
  }
  return {
    contentType: content.contentType as MessageContentType,
    data: recordParam(value as Record<string, unknown>, "data"),
  };
}

export function contentTypeParam(source: Record<string, unknown>): MessageContentType {
  const raw = requiredStringParam(source, "contentType");
  if (!Object.values(MessageContentType).includes(raw as MessageContentType)) {
    throw new Error("contentType is invalid");
  }
  return raw as MessageContentType;
}
