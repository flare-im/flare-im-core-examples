<script setup lang="ts">
import { computed, ref, watch } from "vue";
import { describeSdkError } from "../../shared/errors/describeSdkError";
import { useToast } from "../ui/toast";
import { useRoute, useRouter } from "vue-router";
import {
  FlareConversationDetails as ConversationDetails,
  FlareDangerConfirm,
  FlareComposerActionPanel as ComposerActionPanel,
  FlareStartConversationDialog,
} from "@flare-im/vue-ui/components";
import type { FlareTone } from "@flare-im/vue-ui/contracts";
import { provideFlareWorkbenchUi } from "../../composables/useFlareWorkbenchUi";
import { useFlareSdk } from "../sdk/flareSdkContext";
import { conversationTitle } from "../shared/conversationTitle";
import { useFlareI18n } from "../shared/i18n";
import { useWorkbenchSearch } from "../state/useWorkbenchSearch";
import ConversationNotifyAllSetting from "./ConversationNotifyAllSetting.vue";
import MessagePreviewModal from "./MessagePreviewModal.vue";
import DeveloperConsole from "./DeveloperConsole.vue";
import WorkbenchShell from "./WorkbenchShell.vue";
import WorkbenchChatSearch from "./WorkbenchChatSearch.vue";
import WorkbenchMoreActions from "./WorkbenchMoreActions.vue";
import WorkbenchSettingsSheet from "./WorkbenchSettingsSheet.vue";
import type { WorkbenchShellMode } from "./workbenchShell";

const sdk = useFlareSdk();
const message = useToast();
const router = useRouter();
const route = useRoute();
const { t } = useFlareI18n();
const settingsOpen = ref(false);
const search = useWorkbenchSearch(sdk);
const { chatSearchOpen, messageLocation, findMessage } = search;
const startChatOpen = ref(false);
const moreOpen = ref(false);
const sdkBuildOpen = ref(false);
const previewOpen = ref(false);
const previewMessageId = ref("");
const startConversationType = ref<"single" | "group">("single");
const startPeerUserId = ref("");

watch(startChatOpen, (open) => {
  if (open) {
    startPeerUserId.value = sdk.sdkLab.peerUserId.trim() || "";
  }
});

provideFlareWorkbenchUi({
  messageLocation,
  openMore: () => {
    moreOpen.value = true;
  },
  openStartChat: () => {
    startChatOpen.value = true;
  },
  openSdkBuild: () => {
    sdkBuildOpen.value = true;
  },
  openChatSearch: () => {
    chatSearchOpen.value = true;
  },
  openPreview: (messageId: string) => {
    previewMessageId.value = messageId;
    previewOpen.value = true;
  },
});

const shellMode = computed<WorkbenchShellMode>(() => {
  if (route.name === "chat") return "chat";
  if (route.name === "sdk-lab") return "lab";
  return "conversations";
});

const moreActionCount = computed(() => {
  if (route.name === "chat") return 11;
  if (route.name === "conversations") return 5;
  return 3;
});

const moreDrawerTitle = computed(() => (route.name === "chat" ? t("workbench.chatActions") : t("workbench.more")));
// The details panel shows the connection phase as it is; what to tell the user about it is the connection
// notice's job.
const detailsTone = computed<FlareTone>(() => {
  const phase = sdk.connectionPhase.value;
  if (phase === "online") return "success";
  return phase === "idle" ? "neutral" : "warning";
});

const connectionText = computed(() => sdk.connectionPhase.value);

const diagnosticsText = computed(() => JSON.stringify(sdk.diagnostics.value, null, 2));
const labResultText = computed(() => JSON.stringify(sdk.labResult.value, null, 2));
const previewMessage = computed(() => findMessage(previewMessageId.value));

function navigate(name: "conversations" | "chat" | "sdk-lab"): void {
  void router.push({ name });
}

async function logout(): Promise<void> {
  await sdk.logout();
  await router.replace({ name: "login" });
}

async function conversationOpenChat(): Promise<void> {
  const peerUserId = startPeerUserId.value.trim();
  if (!peerUserId) return;
  await sdk.openPeerConversation(startConversationType.value, peerUserId);
  startChatOpen.value = false;
  await router.push({ name: "chat" });
}

const dangerOperation = ref<{ kind: 'delete' | 'clear_history'; conversationId: string; userId: string; target: string }>();
const dangerBusy = ref(false);
const dangerError = ref('');
function requestConversationDanger(kind: 'delete' | 'clear_history'): void {
  const conversationId = sdk.activeConversationId.value;
  if (!conversationId) return;
  dangerError.value = '';
  dangerOperation.value = { kind, conversationId, userId: sdk.currentUserId.value,
    target: sdk.activeConversation.value ? conversationTitle(sdk.activeConversation.value) : conversationId };
}
async function confirmConversationDanger(): Promise<void> {
  const request = dangerOperation.value;
  if (!request || dangerBusy.value) return;
  if (request.conversationId !== sdk.activeConversationId.value || request.userId !== sdk.currentUserId.value) {
    dangerError.value = '当前会话已切换，请关闭并重新确认';
    return;
  }
  dangerBusy.value = true;
  dangerError.value = '';
  try {
    await sdk.runConversationOperation(request.kind);
    dangerOperation.value = undefined;
    if (request.kind === 'delete') await router.replace({ name: 'conversations' });
  } catch (error) {
    dangerError.value = operationErrorText(error, '操作未完成，请重试');
  } finally { dangerBusy.value = false; }
}
async function conversationDelete(): Promise<void> {
  requestConversationDanger('delete');
}

async function conversationPullFromServer(): Promise<void> {
  if (route.name === "chat") {
    await sdk.syncActiveConversation();
    await sdk.runSyncOperation("read");
    return;
  }
  await sdk.syncConversationsFromServer();
}

async function chatEnterLoadAndMarkRead(): Promise<void> {
  await conversationPullFromServer();
}

async function runActiveConversationAction(kind: string): Promise<void> {
  if (!sdk.activeConversationId.value) return;
  if (kind === "delete") {
    await conversationDelete();
  } else if (kind === 'clear_history') {
    requestConversationDanger('clear_history');
  } else {
    await sdk.runConversationOperation(kind);
  }
  moreOpen.value = false;
}

function operationErrorText(error: unknown, fallback: string): string {
  // 直接透 error.message 会把核心的错误文本甩给用户；按 SDK 失败的 i18n key 出文案。
  return describeSdkError(error, fallback);
}

async function buildFromAction(op: string): Promise<void> {
  try {
    await sdk.buildFromComposerAction(op, "");
    sdkBuildOpen.value = false;
  } catch (error) {
    message.error(operationErrorText(error, t("toast.sendFailed")));
  }
}
</script>

<template>
  <FlareDangerConfirm :open="Boolean(dangerOperation)"
    :title="dangerOperation?.kind === 'delete' ? '删除会话' : '清空聊天记录'"
    description="请确认操作对象。此操作会更改会话或聊天记录。"
    :target="dangerOperation?.target || ''" :busy="dangerBusy" :error="dangerError"
    :confirm-text="dangerOperation?.kind === 'delete' ? '删除会话' : '清空记录'"
    @confirm="confirmConversationDanger" @cancel="dangerOperation = undefined" />
  <WorkbenchShell
    v-model:more-open="moreOpen"
    v-model:chat-search-open="chatSearchOpen"
    v-model:sdk-build-open="sdkBuildOpen"
    v-model:preview-open="previewOpen"
    :mode="shellMode"
    :more-title="moreDrawerTitle"
    :more-action-count="moreActionCount"
    :message-unread-count="sdk.totalUnread.value"
    :navigation-label="t('workbench.navigationLabel')"
    :messages-label="t('nav.conversations')"
    :lab-label="t('nav.sdkLab')"
    :logout-label="t('common.logout')"
    @navigate-messages="navigate('conversations')"
    @navigate-lab="navigate('sdk-lab')"
    @logout="logout"
  >
    <template #conversation>
      <router-view name="conversation" />
    </template>

    <template #main>
      <router-view name="main" />
    </template>

    <template #details>
      <ConversationDetails
        :conversation="sdk.activeConversation.value"
        :connection-text="connectionText"
        :tone="detailsTone"
        :message-count="sdk.messages.value.length"
        :latest-message-id="sdk.activeLatestMessageId.value"
        @sync="chatEnterLoadAndMarkRead"
        @mark-read="sdk.runSyncOperation('read')"
        @mark-unread="sdk.runConversationOperation('mark_unread')"
        @pin="(pinned) => sdk.runConversationOperation(pinned ? 'pin' : 'unpin')"
        @mute="(muted) => sdk.runConversationOperation(muted ? 'mute' : 'unmute')"
        @archive="(archived) => sdk.runConversationOperation(archived ? 'archive' : 'unarchive')"
        @clear-history="requestConversationDanger('clear_history')"
        @delete="conversationDelete"
        @open-devtools="navigate('sdk-lab')"
      />
      <ConversationNotifyAllSetting :conversation="sdk.activeConversation.value" />
    </template>

    <template #more>
      <WorkbenchMoreActions
        :details-tone="detailsTone"
        :connection-text="connectionText"
        @start-chat="startChatOpen = true; moreOpen = false"
        @search="chatSearchOpen = true; moreOpen = false"
        @sync="conversationPullFromServer(); moreOpen = false"
        @conversation-action="runActiveConversationAction"
        @open-lab="navigate('sdk-lab'); moreOpen = false"
        @settings="settingsOpen = true; moreOpen = false"
        @logout="logout(); moreOpen = false"
      />
    </template>

    <template #chat-search>
      <WorkbenchChatSearch :search="search" />
    </template>

    <template #sdk-build>
      <ComposerActionPanel @action="buildFromAction($event.id)" />
      <DeveloperConsole
        class="sdk-build-console"
        :diagnostics-text="diagnosticsText"
        :lab-result-text="labResultText"
        :lab-busy="sdk.labBusy.value"
        :build-options="sdk.messageBuildOptions.value"
        :dispatch-options="sdk.messageDispatchOptions"
        :sdk-lab="sdk.sdkLab"
        :events="sdk.events.value"
        @session="sdk.runSessionDiagnostics"
        @events="sdk.runEventOperation"
        @open-peer="sdk.openPeerConversation"
        @build-send="sdk.buildAndSendMessage()"
        @dispatch="sdk.runDispatch()"
        @conversation="sdk.runConversationOperation"
        @sync="sdk.runSyncOperation"
        @presence="sdk.runPresenceOperation"
        @media="sdk.runMediaOperation"
        @capability="sdk.runCapabilityOperation"
      />
    </template>

    <template #preview>
      <MessagePreviewModal :message="previewMessage" />
    </template>
  </WorkbenchShell>

  <FlareStartConversationDialog
    v-model:open="startChatOpen"
    v-model:peer-user-id="startPeerUserId"
    v-model:conversation-type="startConversationType"
    :busy="sdk.labBusy.value"
    @confirm="conversationOpenChat"
  />
  <WorkbenchSettingsSheet v-model:open="settingsOpen" />
</template>
