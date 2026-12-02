import { computed,ref,watch,type Ref } from "vue";
import { formatBytes } from "@flare-im/vue-ui/contracts";
import type { NotificationStatus } from "@flare-im/vue-ui/components";
import { describeSdkError } from "../../shared/errors/describeSdkError";
import { useToast } from "../ui/toast";
import { useFlareI18n } from "../shared/i18n";
import type { FlareSdkContext } from "../sdk/flareSdkContext";
import { useNotificationAlertSettings } from "./notificationAlertSettings";
import { useNotificationPermission } from "../infrastructure/notifications/notificationPermission";
import {
  loadDownloadLocation,
  mediaCacheBytes,
  pickDownloadLocation,
  resetDownloadLocation,
  type DownloadLocation,
} from "../infrastructure/media/downloadLocation";

export function useWorkbenchSettings(sdk: Pick<FlareSdkContext, "client" | "loggedIn">, settingsOpen: Ref<boolean>) {
  const { t, locale } = useFlareI18n();
  const message = useToast();

  // ── 下载位置与本地媒体缓存（核心 SDK）：设置面板打开时读一次 ──────────────────────
  const downloadLocation = ref<DownloadLocation | null>(null);
  const mediaCacheSize = ref<number | null>(null);
  const clearCacheOpen = ref(false);
  const clearingCache = ref(false);
  const downloadLocationText = computed(() => {
    const current = downloadLocation.value;
    if (!current) return "";
    return current.managedByBrowser ? t("workbench.downloadLocationBrowser") : current.directory;
  });
  const mediaCacheText = computed(() => formatBytes(mediaCacheSize.value, locale.value) ?? t("workbench.notMeasured"));

  async function refreshStorageSettings(): Promise<void> {
    try {
      downloadLocation.value = await loadDownloadLocation(sdk.client.media);
    } catch {
      downloadLocation.value = null;
    }
    mediaCacheSize.value = await mediaCacheBytes(sdk.client.media).catch(() => null);
  }

  async function chooseDownloadLocation(): Promise<void> {
    try {
      if (await pickDownloadLocation(sdk.client.media, downloadLocation.value?.directory ?? "")) {
        await refreshStorageSettings();
        message.success(downloadLocationText.value);
      }
    } catch (error) {
      message.error(describeSdkError(error) || t("workbench.downloadLocationUnwritable"));
    }
  }

  async function useDefaultDownloadLocation(): Promise<void> {
    try {
      await resetDownloadLocation(sdk.client.media);
      await refreshStorageSettings();
    } catch (error) {
      message.error(describeSdkError(error) || t("workbench.downloadLocationUnwritable"));
    }
  }

  async function confirmClearCache(): Promise<void> {
    clearingCache.value = true;
    try {
      await sdk.client.media.clearMediaCache();
      clearCacheOpen.value = false;
      message.success(t("workbench.cacheCleared"));
      await refreshStorageSettings();
    } catch (error) {
      message.error(describeSdkError(error) || t("workbench.clearCacheFailed"));
    } finally {
      clearingCache.value = false;
    }
  }

  // ── 新消息通知：系统权限（宿主给的）与账号级的勿扰、预览、多设备（核心）。设置面板打开时各读一次 ─────────────
  const notificationPermission = useNotificationPermission();
  /** The permission as the kit's row says it; null hides the row (no host permission, or the runtime has none). */
  const notificationStatus = computed<NotificationStatus | null>(() => {
    switch (notificationPermission?.state.value) {
      case "granted": return "on";
      case "denied": return "off";
      case "prompt": return "notTurnedOn";
      default: return null;
    }
  });
  // The row asks only while the system still can; on and off are changed in the browser or system settings, which a
  // page cannot open, so the row then only tells.
  const notificationStatusListener = computed(() =>
    notificationPermission && notificationStatus.value === "notTurnedOn"
      ? { statusAction: () => void notificationPermission.request() }
      : {});
  const notificationStatusFooter = computed(() =>
    notificationStatus.value === "off" ? t("workbench.notificationsOffHint") : undefined);
  const alertSettings = useNotificationAlertSettings(sdk.client, () => {
    message.error(t("workbench.notificationSettingsSaveFailed"));
  });
  const alertPreferences = alertSettings.preferences;
  const alertSettingsLoadFailed = alertSettings.loadFailed;

  watch(settingsOpen, (open) => {
    if (!open) return;
    void refreshStorageSettings();
    void notificationPermission?.refresh();
    if (sdk.loggedIn.value) void alertSettings.load();
  });

  return {
    downloadLocation,
    downloadLocationText,
    mediaCacheSize,
    mediaCacheText,
    clearCacheOpen,
    clearingCache,
    chooseDownloadLocation,
    useDefaultDownloadLocation,
    confirmClearCache,
    notificationStatus,
    notificationStatusListener,
    notificationStatusFooter,
    alertSettings,
    alertPreferences,
    alertSettingsLoadFailed,
  };
}
