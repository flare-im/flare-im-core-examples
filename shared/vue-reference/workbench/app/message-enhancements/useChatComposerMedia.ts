import { ref,type Ref } from "vue";
import { callPlatform } from "@flare-im/vue-ui/contracts";
import { useFlarePlatform } from "@flare-im/vue-ui/composables";
import { resolveAppMediaLocalPath } from "../infrastructure/media/appMediaResolver";
import { resolveComposerAction,type ComposerActionDefinition } from "./messageTypeRegistry";
import type { ComposerPayloadRequest,EnhancedMessageKind,MediaComposerPreviewItem } from "./types";
import type { createMessageOperationAdapter } from "./messageOperations";
import type { useMessageInteractionState } from "./useMessageInteractionState";
import { describeSdkError } from "../../shared/errors/describeSdkError";
import { useFlareI18n } from "../shared/i18n";
import { useToast } from "../ui/toast";
import type { FlareSdkContext } from "../sdk/flareSdkContext";

type VoiceRecordingPayload = {
  blob: Blob;
  durationMs: number;
  mimeType: string;
  fileName: string;
};
type ComposerMediaSource = {
  sourcePath: string;
  sourceUrl?: string;
  fileName: string;
  mimeType: string;
  fileSize: number;
};

export function useChatComposerMedia({
  sdk, interactions, operations, composerPanel, sending, scrollToBottom, setComposerTextSilently,
  clearComposerDraft, prepareComposerSend, withComposerSendDeadline, sendComposerPayload,
}: {
  sdk: Pick<FlareSdkContext, "activeConversationId">;
  interactions: Pick<ReturnType<typeof useMessageInteractionState>, "closeComposerAction">;
  operations: Pick<ReturnType<typeof createMessageOperationAdapter>, "sendComposerPayload">;
  composerPanel: Ref<"emoji" | "sticker" | "more" | null>;
  sending: Ref<boolean>;
  scrollToBottom: () => void | Promise<void>;
  setComposerTextSilently: (text: string) => void;
  clearComposerDraft: (conversationId?: string, immediate?: boolean) => Promise<void> | void;
  prepareComposerSend: () => void;
  withComposerSendDeadline: <T>(task: Promise<T>) => Promise<T>;
  sendComposerPayload: (payload: ComposerPayloadRequest, options?: { rethrow?: boolean }) => Promise<void>;
}) {
  const { t } = useFlareI18n();
  const message = useToast();

  const platform = useFlarePlatform();

  const handledVoicePayloads = new WeakSet<VoiceRecordingPayload>();

  const activeMediaAction = ref<ComposerActionDefinition | null>(null);
  const mediaPreviewOpen = ref(false);
  const mediaPreviewItems = ref<MediaComposerPreviewItem[]>([]);

  function isMediaComposerAction(action: ComposerActionDefinition | undefined): action is ComposerActionDefinition {
    if (!action?.acceptsFiles) return false;
    return ["file", "image", "video", "audio", "imageGroup"].includes(action.kind);
  }

  function mediaAcceptForKind(kind: EnhancedMessageKind): string {
    if (kind === "image" || kind === "imageGroup") return "image/*";
    if (kind === "video") return "video/*";
    if (kind === "audio") return "audio/*";
    return "";
  }

  function mediaNameFromPath(path: string): string {
    const normalized = path.replace(/\\/g, "/");
    return normalized.split("/").filter(Boolean).pop() || path;
  }

  function revokeMediaPreviewUrls(): void {
    for (const item of mediaPreviewItems.value) {
      if (item.previewUrl?.startsWith("blob:") && typeof URL !== "undefined" && typeof URL.revokeObjectURL === "function") {
        URL.revokeObjectURL(item.previewUrl);
      }
    }
  }

  function setMediaPreviewItems(action: ComposerActionDefinition, items: MediaComposerPreviewItem[]): void {
    revokeMediaPreviewUrls();
    activeMediaAction.value = action;
    mediaPreviewItems.value = items;
    mediaPreviewOpen.value = items.length > 0;
  }

  function mediaActionForSelection(action: ComposerActionDefinition, count: number): ComposerActionDefinition {
    if (action.kind === "image" && count > 1) {
      return resolveComposerAction("create_image_group") ?? action;
    }
    return action;
  }

  function closeMediaPreview(): void {
    revokeMediaPreviewUrls();
    mediaPreviewItems.value = [];
    mediaPreviewOpen.value = false;
    activeMediaAction.value = null;
  }

  function removeMediaPreviewItem(id: string): void {
    if (sending.value) return;
    const item = mediaPreviewItems.value.find(item => item.id === id);
    if (item?.previewUrl?.startsWith("blob:")) URL.revokeObjectURL(item.previewUrl);
    mediaPreviewItems.value = mediaPreviewItems.value.filter(item => item.id !== id);
    if (!mediaPreviewItems.value.length) closeMediaPreview();
  }

  async function openMediaComposer(action: ComposerActionDefinition): Promise<void> {
    composerPanel.value = null;
    interactions.closeComposerAction();
    activeMediaAction.value = action;
    const multiple = action.kind === "image" || Boolean(action.multipleFiles);
    // The platform contract owns the native surface: DOM input on web, the
    // dialog plugin on Tauri. A dismissed picker is CANCELLED and stays silent.
    const result = action.kind === "image"
      ? await callPlatform(platform.adapter.value, "pickImages", { multiple })
      : await callPlatform(platform.adapter.value, "pickFiles", {
          multiple,
          accept: mediaAcceptForKind(action.kind).split(",").map((entry) => entry.trim()).filter(Boolean),
        });
    if (!result.ok) {
      activeMediaAction.value = null;
      if (result.error.code !== "CANCELLED") message.error(result.error.message || t("toast.mediaPickFailed"));
      return;
    }
    const files = result.value.map((item) => item.file).filter((file): file is File => Boolean(file));
    if (files.length) {
      previewMediaFiles(action, files);
      return;
    }
    const paths = result.value.map((item) => item.path?.trim() ?? "").filter(Boolean);
    if (!paths.length) {
      activeMediaAction.value = null;
      return;
    }
    const previewAction = mediaActionForSelection(action, paths.length);
    setMediaPreviewItems(previewAction, paths.map((path, index) => ({
      id: `${previewAction.kind}:path:${index}:${path}`,
      kind: previewAction.kind,
      name: mediaNameFromPath(path),
      sourcePath: path,
      previewUrl: previewAction.kind === "file" ? "" : resolveAppMediaLocalPath(path),
    })));
  }

  function handleDroppedFiles(files: File[]): void {
    if (!files.length || sending.value) return;
    const op = files.every((file) => file.type.startsWith('image/'))
      ? 'create_image' : files.length === 1 && files[0].type.startsWith('video/') ? 'create_video' : 'create_file';
    const action = resolveComposerAction(op);
    if (action) previewMediaFiles(action, files);
  }

  function previewMediaFiles(action: ComposerActionDefinition, selected: File[]): void {
    const files = action.kind === "image" || action.multipleFiles ? selected : selected.slice(0, 1);
    if (!files.length) return;
    const previewAction = mediaActionForSelection(action, files.length);
    setMediaPreviewItems(previewAction, files.map((file, index) => ({
      id: `${previewAction.kind}:file:${index}:${file.name}:${file.size}:${file.lastModified}`,
      kind: previewAction.kind,
      name: file.name,
      file,
      mimeType: file.type || "application/octet-stream",
      size: file.size,
      previewUrl: typeof URL !== "undefined" && typeof URL.createObjectURL === "function"
        ? URL.createObjectURL(file)
        : "",
    })));
  }

  /**
   * 把浏览器里的 Blob/File 转成核心可识别的 `data:` 定位符。
   *
   * 核心的 `send_with_media` 会把 `data:` / `blob:` / iOS `ph://` / 小程序临时路径
   * 一律当作**待上传的本地媒体**：先把消息以 `uploading` 状态落库并发总线（气泡立刻出现），
   * 再上传并按字节回填进度，最后才真正发送。`https://` 则被视为已就绪的远端资源，
   * 核心不再上传——那是「应用自己上传后用资源地址发送」的口子。
   *
   * 所以应用**不应该**自己调 media.upload_*：那样上传期间没有气泡也没有进度，
   * 消息要等上传完成才出现。
   */
  async function blobToCoreDataUrl(
    blob: Blob,
    fileName: string,
    mimeType: string,
  ): Promise<string> {
    const raw = await new Promise<string>((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(String(reader.result ?? ""));
      reader.onerror = () => reject(reader.error ?? new Error("file read failed"));
      reader.readAsDataURL(blob);
    });
    const comma = raw.indexOf(",");
    const body = comma >= 0 ? raw.slice(comma + 1) : raw;
    const type = mimeType || blob.type || "application/octet-stream";
    return `data:${type};name=${encodeURIComponent(fileName)};size=${blob.size};base64,${body}`;
  }

  async function fileToCoreDataUrl(file: File): Promise<string> {
    const raw = await new Promise<string>((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(String(reader.result ?? ""));
      reader.onerror = () => reject(reader.error ?? new Error("file read failed"));
      reader.readAsDataURL(file);
    });
    const comma = raw.indexOf(",");
    const body = comma >= 0 ? raw.slice(comma + 1) : raw;
    const mimeType = file.type || "application/octet-stream";
    return `data:${mimeType};name=${encodeURIComponent(file.name)};size=${file.size};base64,${body}`;
  }

  function uploadRecord(value: unknown): Record<string, unknown> {
    return value && typeof value === "object" && !Array.isArray(value)
      ? value as Record<string, unknown>
      : {};
  }

  function normalizedUploadRecord(value: unknown): Record<string, unknown> {
    const source = uploadRecord(value);
    const result = { ...source };
    for (const key of ["data", "file", "media", "result", "payload"]) {
      const nested = uploadRecord(source[key]);
      for (const [nestedKey, nestedValue] of Object.entries(nested)) {
        if (result[nestedKey] === undefined) result[nestedKey] = nestedValue;
      }
    }
    return result;
  }

  function uploadStringValue(source: Record<string, unknown>, ...keys: string[]): string {
    for (const key of keys) {
      const value = source[key];
      if (typeof value === "string" && value.trim()) return value.trim();
    }
    return "";
  }

  function uploadNumberValue(source: Record<string, unknown>, ...keys: string[]): number {
    for (const key of keys) {
      const raw = source[key];
      if (typeof raw === "number" && Number.isFinite(raw) && raw > 0) return raw;
      if (typeof raw === "string" && raw.trim()) {
        const value = Number(raw);
        if (Number.isFinite(value) && value > 0) return value;
      }
    }
    return 0;
  }

  async function uploadAudioMediaItem(item: MediaComposerPreviewItem): Promise<ComposerMediaSource> {
    const fileName = item.name || item.file?.name || mediaNameFromPath(item.sourcePath ?? "") || `audio-${Date.now()}.webm`;
    const mimeType = item.mimeType || item.file?.type || "audio/webm";
    const fileSize = item.size ?? item.file?.size ?? 0;
    // 与图片/视频/文件保持一致：交出本地定位符，由核心负责上传与进度。
    // 这里原来先调 media.upload_* 自己传完再发，导致上传期间既没有气泡也没有进度，
    // 消息要等整段上传结束才出现——这正是要消除的应用侧重复实现。
    if (item.file) {
      return {
        sourcePath: await blobToCoreDataUrl(item.file, fileName, mimeType),
        fileName,
        mimeType,
        fileSize,
      };
    }
    if (item.sourcePath) {
      // 已是本地路径（iOS ph:// / 小程序临时路径 / blob:），核心同样会识别并上传。
      return { sourcePath: item.sourcePath, fileName, mimeType, fileSize };
    }
    throw new Error("missing selected audio file");
  }

  async function mediaItemSource(item: MediaComposerPreviewItem, kind: EnhancedMessageKind): Promise<ComposerMediaSource> {
    if (kind === "audio") return uploadAudioMediaItem(item);
    if (item.sourcePath) {
      return {
        sourcePath: item.sourcePath,
        fileName: item.name,
        mimeType: item.mimeType ?? "",
        fileSize: item.size ?? 0,
      };
    }
    if (!item.file) throw new Error("missing selected media file");
    return {
      sourcePath: await fileToCoreDataUrl(item.file),
      fileName: item.name,
      mimeType: item.mimeType ?? item.file.type ?? "application/octet-stream",
      fileSize: item.size ?? item.file.size,
    };
  }

  async function sendMediaPreview(description: string): Promise<void> {
    const action = activeMediaAction.value;
    if (!action || sending.value) return;
    const items = [...mediaPreviewItems.value];
    if (!items.length) return;
    const sources = await Promise.all(items.map((item) => mediaItemSource(item, action.kind)));
    const first = sources[0];
    if (!first) return;
    const params: Record<string, unknown> = {
      description,
      sourcePath: first.sourcePath,
      sourceUrl: first.sourceUrl ?? "",
      fileName: first.fileName,
      mimeType: first.mimeType,
      fileSize: first.fileSize,
      size: first.fileSize,
    };
    if (action.kind === "image") params.imageId = first.sourcePath;
    if (action.kind === "video") params.videoId = first.sourcePath;
    if (action.kind === "audio") params.audioId = first.sourcePath;
    if (action.kind === "file") params.fileId = first.sourcePath;
    if (action.kind === "imageGroup") {
      params.imageSources = sources.map((source) => ({
        imageId: source.sourcePath,
        fileName: source.fileName,
        mimeType: source.mimeType,
        size: source.fileSize,
      }));
    }
    closeMediaPreview();
    await sendComposerPayload(action.buildRequest(params, []), { rethrow: true });
  }

  async function sendVoiceRecording(recording: VoiceRecordingPayload): Promise<void> {
    if (!sdk.activeConversationId.value) {
      message.warning(t("error.selectConversationFirst"));
      return;
    }
    if (sending.value) return;
    const action = resolveComposerAction("create_audio");
    if (!action) {
      message.error(t("toast.voiceBuilderUnavailable"));
      return;
    }

    prepareComposerSend();
    sending.value = true;
    try {
      const mimeType = recording.mimeType || "audio/mp4";
      const fileName = recording.fileName || `voice-${Date.now()}.m4a`;
      const size = recording.blob.size;
      // 同上：交给核心上传，录完立刻出气泡并显示上传进度。
      const localLocator = await blobToCoreDataUrl(recording.blob, fileName, mimeType);
      const source = { sourcePath: localLocator, sourceUrl: "", fileName, mimeType, fileSize: size };
      // 同文本路径：不等 ack。语音还要先上传，等下去会把输入区锁住更久，
      // 期间的点击会被 `sending` 守卫静默丢弃。
      void withComposerSendDeadline(operations.sendComposerPayload(action.buildRequest({
        audioId: source.sourcePath,
        sourcePath: source.sourcePath,
        sourceUrl: source.sourceUrl ?? "",
        fileName: source.fileName,
        mimeType: source.mimeType,
        size: source.fileSize || size,
        fileSize: source.fileSize || size,
        durationMs: recording.durationMs,
        description: t("toast.voiceMessageDesc"),
      }))).catch((error: unknown) => {
        const detail = describeSdkError(error);
        message.error(detail || t("toast.voiceSendFailed"));
      });
      setComposerTextSilently("");
      clearComposerDraft(undefined, true);
      composerPanel.value = null;
      await scrollToBottom();
    } catch (error) {
      const detail = describeSdkError(error);
      message.error(detail || t("toast.voiceSendFailed"));
    } finally {
      sending.value = false;
    }
  }

  function handleComposerVoicePayload(payload: VoiceRecordingPayload): void {
    if (handledVoicePayloads.has(payload)) return;
    handledVoicePayloads.add(payload);
    void sendVoiceRecording(payload);
  }

  function handleComposerVoiceDomEvent(event: Event): void {
    const detail = (event as CustomEvent<VoiceRecordingPayload>).detail;
    if (!detail || !(detail.blob instanceof Blob)) return;
    handleComposerVoicePayload(detail);
  }

  return {
    activeMediaAction,
    mediaPreviewOpen,
    mediaPreviewItems,
    isMediaComposerAction,
    closeMediaPreview,
    removeMediaPreviewItem,
    openMediaComposer,
    handleDroppedFiles,
    sendMediaPreview,
    sendVoiceRecording,
    handleComposerVoicePayload,
    handleComposerVoiceDomEvent,
  };
}
