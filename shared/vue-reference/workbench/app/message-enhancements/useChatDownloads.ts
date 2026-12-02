import { computed,ref,type Ref } from "vue";
import type { Message } from "@flare-im/sdk/web";
import { listMessageMediaDownloadSources,proxiedMediaUrl,type MessageMediaDownloadSource } from "@flare-im/vue-ui/utils";
import type { MessageMenuConfig } from "@flare-im/vue-ui/utils";
import { resolveMessageMenuActions } from "./messageTypeRegistry";
import { canRevealDownloadedMedia,revealDownloadedMediaFile,startBrowserDownload } from "../infrastructure/media/downloadedMediaActions";
import { describeSdkError } from "../../shared/errors/describeSdkError";
import { useFlareI18n } from "../shared/i18n";
import { useToast } from "../ui/toast";
import type { FlareSdkContext } from "../sdk/flareSdkContext";

type MediaDownloadAction = "download" | "openFolder";
type MediaDownloadState = "notDownloaded" | "downloading" | "downloaded";
type MessageMediaDownloadUiState = "idle" | "downloading" | "downloaded" | "openFolder";

export function useChatDownloads(sdk: Pick<FlareSdkContext, "client" | "currentUserId" | "form" | "messages">, multiSelectMode: Ref<boolean>, isConnected: Readonly<Ref<boolean>>) {
  const { t } = useFlareI18n();
  const message = useToast();

  const mediaDownloadStates = ref<Record<string, MediaDownloadState>>({});
  const mediaDownloadRefreshInFlight = ref(false);

  const messageMenuConfig = computed<MessageMenuConfig>(() => ({
    resolveVisible: ({ message: row }) =>
      resolveMessageMenuActions(row as unknown as Message, {
        currentUserId: sdk.currentUserId.value || sdk.form.userId,
        connected: isConnected.value,
        multiSelectMode: multiSelectMode.value,
      }),
    resolveMediaAction: ({ message: row, hasDownloadableMedia }) => {
      if (!hasDownloadableMedia) return null;
      const first = firstMediaDownloadSource(row);
      if (!first) return null;
      const state = mediaDownloadStates.value[first.downloadKey];
      if (state === "downloading") return null;
      if (state === "downloaded") {
        return canRevealDownloadedMedia() ? "openMediaFolder" : "downloadMedia";
      }
      return "downloadMedia";
    },
  }));

  const messageMediaDownloadUiStates = computed<Record<string, MessageMediaDownloadUiState>>(() => {
    const states: Record<string, MessageMediaDownloadUiState> = {};
    const canOpenFolder = canRevealDownloadedMedia();
    for (const row of sdk.messages.value) {
      const messageRow = row as unknown as Message;
      const source = firstMediaDownloadSource(messageRow);
      if (!source) continue;
      const state = mediaDownloadStates.value[source.downloadKey];
      if (state === "downloading") {
        states[mediaMessageId(messageRow)] = "downloading";
      } else if (state === "downloaded" && canOpenFolder) {
        states[mediaMessageId(messageRow)] = "openFolder";
      }
    }
    return states;
  });

  function mediaMessageId(row: Message): string {
    return row.serverId || row.clientMsgId;
  }

  function findMessageByActionId(id: string): Message | undefined {
    return sdk.messages.value.find((row) => mediaMessageId(row as unknown as Message) === id) as Message | undefined;
  }

  /** Save sources of [row]; a file path on this device counts only in the user's own messages. */
  function mediaDownloadSources(row: unknown): MessageMediaDownloadSource[] {
    return listMessageMediaDownloadSources(row as unknown as Parameters<typeof listMessageMediaDownloadSources>[0], {
      currentUserId: (sdk.currentUserId.value || sdk.form.userId).trim(),
    });
  }

  function firstMediaDownloadSource(row: unknown): MessageMediaDownloadSource | null {
    const sources = mediaDownloadSources(row);
    return sources[0] ?? null;
  }

  function savedPathFromResponse(response: unknown): string {
    if (typeof response === "string") return response.trim();
    if (!response || typeof response !== "object") return "";
    const record = response as Record<string, unknown>;
    const value = record.path ?? record.savedPath ?? record.localPath;
    return typeof value === "string" ? value.trim() : "";
  }

  function mediaDownloadRequest(source: MessageMediaDownloadSource): Record<string, unknown> {
    return {
      downloadKey: source.downloadKey,
      displayFileName: source.displayFileName,
      ...(source.sourcePath ? { sourcePath: source.sourcePath } : {}),
      ...(!source.remoteFileId && source.sourceHttpUrl ? { sourceHttpUrl: source.sourceHttpUrl } : {}),
      ...(source.remoteFileId ? { remoteFileId: source.remoteFileId } : {}),
      ...(source.mimeType ? { mimeType: source.mimeType } : {}),
    };
  }

  function isNativeDownloadUnsupported(error: unknown): boolean {
    const record = error && typeof error === "object" ? (error as Record<string, unknown>) : {};
    const code = String(record.code ?? "");
    const operation = String(record.operation ?? "");
    const detail = error instanceof Error ? error.message : String(error ?? "");
    return (
      code === "operation.not_supported" ||
      operation.includes("media.download_file_to_downloads") ||
      detail.includes("operation.not_supported") ||
      detail.includes("Native media cache is disabled")
    );
  }

  async function resolveBrowserDownloadUrl(source: MessageMediaDownloadSource): Promise<string> {
    if (source.remoteFileId) {
      try {
        const url = await sdk.client.media.resolveDisplayUrl({
          fileId: source.remoteFileId,
          mediaUrl: source.sourceHttpUrl ?? "",
        });
        return proxiedMediaUrl(url);
      } catch {
        // Fall through to explicit browser/source URLs when the runtime cannot resolve media access.
      }
    }
    if (source.browserUrl) return proxiedMediaUrl(source.browserUrl);
    if (source.sourceHttpUrl) return proxiedMediaUrl(source.sourceHttpUrl);
    return "";
  }

  function setMediaDownloadState(source: MessageMediaDownloadSource, state: MediaDownloadState): void {
    mediaDownloadStates.value = {
      ...mediaDownloadStates.value,
      [source.downloadKey]: state,
    };
  }

  async function downloadMediaSource(source: MessageMediaDownloadSource): Promise<void> {
    setMediaDownloadState(source, "downloading");
    try {
      const response = await sdk.client.media.downloadFileToDownloads(mediaDownloadRequest(source));
      const savedPath = savedPathFromResponse(response);
      if (savedPath) {
        const record = (response ?? {}) as Record<string, unknown>;
        // web：交给浏览器下载的文件，页面看不到它落在哪，也打不开所在文件夹。
        const byBrowser = record.savedVia === "browser";
        setMediaDownloadState(source, byBrowser ? "notDownloaded" : "downloaded");
        const location = String(record.directory ?? "").trim();
        message.success(
          byBrowser
            ? t("toast.downloadStarted")
            : location
              ? t("toast.savedTo", { location })
              : t("toast.downloaded"),
        );
        return;
      }
    } catch (error) {
      if (!isNativeDownloadUnsupported(error)) {
        setMediaDownloadState(source, "notDownloaded");
        throw error;
      }
    }

    const browserUrl = await resolveBrowserDownloadUrl(source);
    if (!browserUrl) {
      setMediaDownloadState(source, "notDownloaded");
      throw new Error(t("toast.noDownloadUrl"));
    }
    try {
      await startBrowserDownload(browserUrl, source.displayFileName);
      setMediaDownloadState(source, "notDownloaded");
    } catch (error) {
      setMediaDownloadState(source, "notDownloaded");
      throw error;
    }
  }

  async function openDownloadedMediaFolder(source: MessageMediaDownloadSource): Promise<void> {
    try {
      const response = await sdk.client.media.getUserDownloadSavedPath({
        downloadKey: source.downloadKey,
        fileId: source.fileId,
      });
      const savedPath = savedPathFromResponse(response);
      if (!savedPath) {
        setMediaDownloadState(source, "notDownloaded");
        await downloadMediaSource(source);
        return;
      }
      const opened = await revealDownloadedMediaFile(savedPath);
      if (opened) {
        setMediaDownloadState(source, "downloaded");
        return;
      }
      await sdk.client.media.deleteUserDownloadRecord({
        downloadKey: source.downloadKey,
        fileId: source.fileId,
      });
      setMediaDownloadState(source, "notDownloaded");
      message.warning(t("toast.localFileMissing"));
    } catch (error) {
      if (!isNativeDownloadUnsupported(error)) {
        throw error;
      }
      await downloadMediaSource(source);
    }
  }

  async function handleMediaAction(id: string, action: MediaDownloadAction): Promise<void> {
    const row = findMessageByActionId(id);
    if (!row) return;
    const sources = mediaDownloadSources(row);
    if (!sources.length) return;
    try {
      if (action === "openFolder") {
        await openDownloadedMediaFolder(sources[0]);
        return;
      }
      for (const source of sources) {
        await downloadMediaSource(source);
      }
    } catch (error) {
      const detail = describeSdkError(error);
      message.error(detail || t("toast.downloadFailed"));
    }
  }

  async function refreshVisibleMediaDownloadStates(): Promise<void> {
    if (!canRevealDownloadedMedia() || mediaDownloadRefreshInFlight.value) return;
    const sourcesByKey = new Map<string, MessageMediaDownloadSource>();
    for (const row of sdk.messages.value) {
      for (const source of mediaDownloadSources(row)) {
        sourcesByKey.set(source.downloadKey, source);
      }
    }
    if (!sourcesByKey.size) return;
    mediaDownloadRefreshInFlight.value = true;
    try {
      const next = { ...mediaDownloadStates.value };
      for (const source of sourcesByKey.values()) {
        if (next[source.downloadKey] === "downloaded") continue;
        try {
          const response = await sdk.client.media.getUserDownloadSavedPath({
            downloadKey: source.downloadKey,
            fileId: source.fileId,
          });
          next[source.downloadKey] = savedPathFromResponse(response)
            ? "downloaded"
            : "notDownloaded";
        } catch (error) {
          if (!isNativeDownloadUnsupported(error)) {
            next[source.downloadKey] = "notDownloaded";
          }
        }
      }
      mediaDownloadStates.value = next;
    } finally {
      mediaDownloadRefreshInFlight.value = false;
    }
  }

  return {
    messageMenuConfig,
    messageMediaDownloadUiStates,
    handleMediaAction,
    refreshVisibleMediaDownloadStates,
  };
}
