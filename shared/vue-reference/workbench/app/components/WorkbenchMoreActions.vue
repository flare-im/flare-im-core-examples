<script setup lang="ts">
import { computed } from "vue";
import { useRoute } from "vue-router";
import {
  AddOutline, ArchiveOutline, CheckmarkDoneOutline, InformationCircleOutline, LogOutOutline,
  MailUnreadOutline, NotificationsOffOutline, PinOutline, SearchOutline, SettingsOutline, SyncOutline, TrashOutline,
} from "@flare-im/vue-ui/icon-glyphs";
import { FlareStatusBanner } from "@flare-im/vue-ui/components";
import type { FlareTone } from "@flare-im/vue-ui/contracts";
import { useFlareSdk } from "../sdk/flareSdkContext";
import { useFlareI18n } from "../shared/i18n";
import { useFlareUpdates } from "../state/update";
import AppIcon from "./AppIcon.vue";
import ConversationNotifyAllSetting from "./ConversationNotifyAllSetting.vue";

defineProps<{ detailsTone: FlareTone; connectionText: string }>();
const emit = defineEmits<{
  'start-chat': [];
  search: [];
  sync: [];
  'conversation-action': [kind: string];
  'open-lab': [];
  settings: [];
  logout: [];
}>();

const route = useRoute();
const sdk = useFlareSdk();
const { t } = useFlareI18n();
const updates = useFlareUpdates();
const activeConversation = computed(() => sdk.activeConversation.value);
const activeConversationUnread = computed(() => Math.max(0, Number(activeConversation.value?.unreadCount ?? 0) || 0));
const activeConversationPinned = computed(() => Boolean(activeConversation.value?.isPinned));
const activeConversationMuted = computed(() => Boolean(activeConversation.value?.isMuted));
const activeConversationArchived = computed(() => Boolean(activeConversation.value?.isArchived));
</script>

<template>
  <section v-if="route.name === 'conversations'" class="account-sheet-header">
    <div class="account-avatar">{{ sdk.form.userId.slice(0, 1).toUpperCase() }}</div>
    <div>
      <span>{{ t('workbench.account') }}</span>
      <strong>{{ sdk.form.userId }}</strong>
    </div>
    <FlareStatusBanner :tone="detailsTone" :text="connectionText" />
  </section>
  <div class="more-action-list">
    <button v-if="route.name === 'conversations'" type="button" @click="emit('start-chat')">
      <AppIcon :icon="AddOutline" /> {{ t('workbench.newChat') }}
    </button>
    <button v-if="route.name === 'chat'" type="button" @click="emit('search')">
      <AppIcon :icon="SearchOutline" /> {{ t('workbench.searchMessages') }}
    </button>
    <button v-if="route.name === 'conversations'" type="button" @click="emit('sync')">
      <AppIcon :icon="SyncOutline" /> {{ t('workbench.pullFromServer') }}
    </button>
    <button v-if="route.name === 'chat'" type="button" @click="emit('sync')">
      <AppIcon :icon="SyncOutline" /> {{ t('workbench.syncAndMarkRead') }}
    </button>
  </div>
  <div v-if="route.name === 'chat' && activeConversation" class="more-action-list more-action-list--grouped">
    <button type="button" @click="emit('conversation-action', activeConversationUnread ? 'mark_read' : 'mark_unread')">
      <AppIcon :icon="activeConversationUnread ? CheckmarkDoneOutline : MailUnreadOutline" />
      {{ activeConversationUnread ? t('conversation.markRead') : t('conversation.markUnread') }}
    </button>
    <button type="button" @click="emit('conversation-action', activeConversationPinned ? 'unpin' : 'pin')">
      <AppIcon :icon="PinOutline" /> {{ activeConversationPinned ? t('conversation.unpin') : t('workbench.pinConv') }}
    </button>
    <button type="button" @click="emit('conversation-action', activeConversationMuted ? 'unmute' : 'mute')">
      <AppIcon :icon="NotificationsOffOutline" /> {{ activeConversationMuted ? t('conversation.unmute') : t('conversation.mute') }}
    </button>
    <button type="button" @click="emit('conversation-action', activeConversationArchived ? 'unarchive' : 'archive')">
      <AppIcon :icon="ArchiveOutline" /> {{ activeConversationArchived ? t('conversation.unarchive') : t('workbench.archiveConv') }}
    </button>
    <button type="button" @click="emit('conversation-action', 'clear_history')">
      <AppIcon :icon="TrashOutline" /> {{ t('conversation.clearHistory') }}
    </button>
    <button type="button" class="more-action-danger" @click="emit('conversation-action', 'delete')">
      <AppIcon :icon="TrashOutline" /> {{ t('conversation.delete') }}
    </button>
  </div>
  <ConversationNotifyAllSetting v-if="route.name === 'chat'" :conversation="activeConversation" />
  <div class="more-action-list more-action-list--grouped">
    <button type="button" @click="emit('open-lab')">
      <AppIcon :icon="InformationCircleOutline" /> {{ t('workbench.sdkRuntimeStatus') }}
    </button>
    <button type="button" @click="emit('settings')">
      <AppIcon :icon="SettingsOutline" /> {{ t("nav.settings") }}
      <span v-if="updates.badge.value" class="more-action-dot" role="img" :aria-label="t('settingsRow.badge')" />
    </button>
    <button type="button" class="more-action-danger" @click="emit('logout')">
      <AppIcon :icon="LogOutOutline" /> {{ t('common.logout') }}
    </button>
  </div>
</template>

<style scoped>
/* The dot of the settings row inside, on the way there: this menu's buttons are drawn here, not by the kit. */
.more-action-dot {
  display: inline-block;
  flex: none;
  width: var(--flare-size-spacing-sm);
  height: var(--flare-size-spacing-sm);
  margin-inline-start: var(--flare-size-spacing-xs);
  border-radius: var(--flare-size-radius-full);
  background: var(--flare-color-error);
}
</style>
