<script setup lang="ts">
import { computed } from "vue";
import { useRouter } from "vue-router";
import {
  FlareButton, FlareDangerConfirm, FlareFormField, FlareFormSheet,
  FlareNotificationAlertSettings, FlareNotificationDeliverySettings,
  FlareSelect, FlareSettingsList, FlareStatusBanner,
} from "@flare-im/vue-ui/components";
import { useFlareTheme, type FlareThemeMode, type FlareThemeVariant } from "@flare-im/vue-ui/theme";
import { useFlareSdk } from "../sdk/flareSdkContext";
import { useFlareI18n, type FlareLocale } from "../shared/i18n";
import { useFlareUpdates } from "../state/update";
import { useWorkbenchSettings } from "../state/useWorkbenchSettings";

const sdk = useFlareSdk();
const router = useRouter();
const { t, locale, setLocale } = useFlareI18n();
const { mode: themeMode, variant: themeVariant, setMode: setThemeMode, setVariant: setThemeVariant } =
  useFlareTheme();

const settingsOpen = defineModel<boolean>("open", { required: true });
const updates = useFlareUpdates();
const aboutSections = computed(() => [{
  items: [{ key: "about", label: t("versionPanel.title"), icon: "info", kind: "navigation" as const, badge: updates.badge.value }],
}]);

const {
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
} = useWorkbenchSettings(sdk, settingsOpen);

const themeModeValue = computed({
  get: () => themeMode.value,
  set: (value: FlareThemeMode) => setThemeMode(value),
});

const themeVariantValue = computed({
  get: () => themeVariant.value,
  set: (value: FlareThemeVariant) => setThemeVariant(value),
});

const localeValue = computed({
  get: () => locale.value,
  set: (value: FlareLocale) => setLocale(value),
});
</script>

<template>
  <FlareFormSheet :open="settingsOpen" :title="t('nav.settings')" @close="settingsOpen = false" @confirm="settingsOpen = false">

      <FlareFormField :label="t('workbench.themeMode')">
        <FlareSelect
          :model-value="themeModeValue" @update:model-value="themeModeValue = $event as FlareThemeMode"
          :options="[
            { label: t('workbench.themeOpt.system'), value: 'system' },
            { label: t('workbench.themeOpt.light'), value: 'light' },
            { label: t('workbench.themeOpt.dark'), value: 'dark' },
          ]"
        />
      </FlareFormField>
      <FlareFormField :label="t('workbench.themeVariant')">
        <FlareSelect
          :model-value="themeVariantValue" @update:model-value="themeVariantValue = $event as FlareThemeVariant"
          :options="[
            { label: t('workbench.variantOpt.default'), value: 'default' },
            { label: t('workbench.variantOpt.compact'), value: 'compact' },
            { label: t('workbench.variantOpt.callDark'), value: 'callDark' },
            { label: t('workbench.variantOpt.highContrast'), value: 'highContrast' },
          ]"
        />
      </FlareFormField>
      <FlareFormField :label="t('workbench.language')">
        <FlareSelect
          :model-value="localeValue" @update:model-value="localeValue = $event as FlareLocale"
          :options="[
            { label: '简体中文', value: 'zh-CN' },
            { label: 'English', value: 'en-US' },
          ]"
        />
      </FlareFormField>
      <FlareNotificationDeliverySettings
        v-if="notificationStatus"
        :status="notificationStatus"
        :footer="notificationStatusFooter"
        v-on="notificationStatusListener"
      />
      <FlareNotificationAlertSettings
        v-if="alertPreferences"
        :value="alertPreferences"
        @change="alertSettings.change"
      />
      <FlareStatusBanner
        v-else-if="alertSettingsLoadFailed"
        tone="danger"
        :text="t('workbench.notificationSettingsLoadFailed')"
        :action-text="t('common.retry')"
        @action="alertSettings.load"
      />
      <FlareSettingsList :sections="aboutSections" @select="settingsOpen = false; router.push({ name: 'about' })" />
      <FlareFormField :label="t('workbench.downloadLocation')">
        <div class="workbench-storage-row">
          <span class="workbench-storage-value">{{ downloadLocationText }}</span>
          <FlareButton v-if="downloadLocation?.canPick" size="sm" variant="secondary" @click="chooseDownloadLocation">
            {{ t("workbench.downloadLocationChange") }}
          </FlareButton>
          <FlareButton v-if="downloadLocation?.isCustom" size="sm" variant="ghost" @click="useDefaultDownloadLocation">
            {{ t("workbench.downloadLocationReset") }}
          </FlareButton>
        </div>
      </FlareFormField>
      <FlareFormField :label="t('workbench.mediaCache')">
        <div class="workbench-storage-row">
          <span class="workbench-storage-value">{{ mediaCacheText }}</span>
          <FlareButton size="sm" variant="secondary" :disabled="!mediaCacheSize" @click="clearCacheOpen = true">
            {{ t("workbench.clearCache") }}
          </FlareButton>
        </div>
      </FlareFormField>
  </FlareFormSheet>
  <FlareDangerConfirm
    :open="clearCacheOpen"
    :title="t('workbench.clearCache')"
    :description="t('workbench.clearCacheConfirm')"
    :target="t('workbench.mediaCache')"
    :confirm-text="t('workbench.clearCache')"
    :busy="clearingCache"
    @confirm="confirmClearCache"
    @cancel="clearCacheOpen = false"
  />
</template>

<style scoped>
.workbench-storage-row {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: var(--flare-size-spacing-sm);
}

.workbench-storage-value {
  flex: 1 1 12rem;
  min-width: 0;
  overflow-wrap: anywhere;
  color: var(--flare-color-text-secondary);
}
</style>
