<script setup lang="ts">
import { computed, onBeforeUnmount, ref } from "vue";
import {
  ChatbubbleEllipsesOutline,
  PinOutline,
} from "@flare-im/vue-ui/icon-glyphs";
import { useRouter } from "vue-router";
import { type Message } from "@flare-im/sdk/web";
import {
  FlareChatWorkspace as ChatWorkspace,
  FlareConversationHeader,
  FlareComposer as EnhancedComposer,
  FlareEmojiStickerPicker as ComposerEmojiStickerPanel,
  FlareMessageBatchToolbar as MessageBatchToolbar,
  FlareMessageList as MessageList,
  FlarePinnedMessageBar as PinnedMessageBar,
  FlareFilterTabs,
  FlareStatusBanner,
  FlareEmptyState,
} from "@flare-im/vue-ui/components";
import type {
  MessageBatchCapabilities,
  MessageLike,
} from "@flare-im/vue-ui/contracts";
import { useFlareSdk } from "../sdk/flareSdkContext";
import { useFlareUpdates } from "../state/update";
import { getMessageText } from "@flare-im/vue-ui/utils";
import { useFlareI18n } from "../shared/i18n";
import ComposerPayloadModal from "../message-enhancements/components/ComposerPayloadModal.vue";
import ForwardModal from "../message-enhancements/components/ForwardModal.vue";
import { FlareComposerMediaPreview as MediaComposerPreviewModal } from "@flare-im/vue-ui/components";
import { createMessageOperationAdapter } from "../message-enhancements/messageOperations";
import { resolveComposerAction } from "../message-enhancements/messageTypeRegistry";
import { useMessageInteractionState } from "../message-enhancements/useMessageInteractionState";
import type { MessageOperationSdk } from "../message-enhancements/types";

import { useChatDownloads } from "../message-enhancements/useChatDownloads";

import { useChatMessageActions } from "../message-enhancements/useChatMessageActions";

import { useChatTimeline } from "../message-enhancements/useChatTimeline";
import { useChatComposer } from "../message-enhancements/useChatComposer";
import { useChatConversationPresentation } from "../message-enhancements/useChatConversationPresentation";

const sdk = useFlareSdk();
const updates = useFlareUpdates();
const router = useRouter();
const { t } = useFlareI18n();

const chatContentTab = ref<"messages" | "pin">("messages");
const messageListRef = ref<InstanceType<typeof MessageList> | null>(null);

const messageInteractionSource = computed(() => sdk.messages.value as unknown as readonly Message[]);
const timelineMessages = computed<readonly MessageLike[]>(() => sdk.messages.value.map((row) => ({
  ...row,
  status: row.localState?.failed
    ? "failed"
    : row.localState?.sending
      ? "sending"
      : row.isRead
        ? "read"
        : "sent",
}) as unknown as MessageLike));
const forwardConversationSource = computed(() => sdk.conversations.value as unknown as readonly import("@flare-im/sdk/web").Conversation[]);
const interactions = useMessageInteractionState(messageInteractionSource);
const operations = createMessageOperationAdapter(sdk as unknown as MessageOperationSdk);
const multiSelectMode = interactions.multiSelectMode;
const selectedMessageIds = interactions.selectedMessageIds;
const selectableMessageIds = interactions.selectableMessageIds;
const selectedMessages = interactions.selectedMessages;
const forwardOpen = interactions.forwardOpen;
const forwardMode = interactions.forwardMode;
const composerActionOpen = interactions.composerActionOpen;
const activeComposerOp = interactions.activeComposerOp;
const batchCapabilities: MessageBatchCapabilities = {
  forwardEach: true,
  forwardMerged: true,
  pin: true,
  pinSelf: true,
  delete: true,
};
const activePayloadAction = computed(() => resolveComposerAction(activeComposerOp.value));
const payloadComposerOpen = computed({
  get: () => Boolean(composerActionOpen.value && activePayloadAction.value && !activePayloadAction.value.acceptsFiles),
  set: (open: boolean) => {
    composerActionOpen.value = open;
    if (!open) activeComposerOp.value = "";
  },
});
const isConnected = computed(() => sdk.connectionPhase.value === "online");
const {
  activeTitle, activeSubtitle, activeTypingText, peerPresenceStatus, chatEmptyState,
  composerMentionCandidates, resolvePeerUserId, mapPresenceStatus,
} = useChatConversationPresentation(sdk);
const {
  composerAttachActions, composerDisabled, composerText, replyMessageId, editingMessageId, composerPanel,
  composerRichMode, sending, composerStackRef, composerRef, composerSurfaceKey, mediaPanelOpen, composerMediaTab,
  canSendText, composerPlaceholder, replyMessage, editingPreview, findMessage, setComposerTextSilently,
  flushComposerDraftNow, cancelScheduledDraft, sendText, sendComposerPayload, resendMessage,
  activeMediaAction, mediaPreviewOpen, mediaPreviewItems, closeMediaPreview, removeMediaPreviewItem,
  handleDroppedFiles, sendMediaPreview, sendVoiceRecording, handleComposerVoicePayload, buildFromAction,
  insertEmojiPackKey, onSendStickerFromPanel, dismissMediaPanel, toggleComposerPanel, setComposerMediaTab,
} = useChatComposer({ sdk, updates, interactions, operations, messageListRef, activeTitle, isConnected });
const operationBusy = computed(() => sending.value || operations.busyKeys.value.size > 0);

const pinnedCount = computed(() => sdk.pinnedMessages.value.length);
const showContentTabs = computed(() =>
  !multiSelectMode.value && Boolean(sdk.activeConversationId.value) && pinnedCount.value > 0,
);
const showingPinnedTab = computed(() => chatContentTab.value === "pin" && pinnedCount.value > 0);
const {
  messageMenuConfig,
  messageMediaDownloadUiStates,
  handleMediaAction,
  refreshVisibleMediaDownloadStates,
} = useChatDownloads(sdk, multiSelectMode, isConnected);

const {
  reactMessage,
  forwardOne,
  recallMessage,
  editMessage,
  cancelEditingMessage,
  markMessage,
  deleteMessage,
  pinMessage,
  startReply,
  startMultiSelect,
  toggleSelected,
  exitMultiSelect,
  handleBatchAction,
  openPreview,
  confirmForward,
  headerActions,
  handleHeaderAction,
} = useChatMessageActions({
  sdk, interactions, operations, replyMessageId, editingMessageId, composerPanel, chatContentTab,
  operationBusy, findMessage, setComposerTextSilently, updateBadge: updates.badge,
});

const {
  clearScrollBottomRetry,
  clearPeerPresenceRefreshTimer,
  handleTimelineAtBottomChange,
  locateMessage,
  syncEmptyChat,
  loadOlderMessages,
  focusPinnedMessage,
} = useChatTimeline({
  sdk, messageListRef, chatContentTab, composerText, replyMessageId, editingMessageId, composerPanel,
  peerPresenceStatus, pinnedCount, resolvePeerUserId, mapPresenceStatus, setComposerTextSilently,
  flushComposerDraftNow, cancelScheduledDraft, exitMultiSelect, refreshVisibleMediaDownloadStates,
});

function back(): void {
  if (multiSelectMode.value) {
    exitMultiSelect();
    return;
  }
  void router.push({ name: "conversations" });
}

onBeforeUnmount(() => {
  clearScrollBottomRetry();
  clearPeerPresenceRefreshTimer();
  operations.dispose();
});
</script>

<template>
  <ChatWorkspace composer-placement="overlay" :selection-mode="multiSelectMode" :label="activeTitle">
    <template #header>
    <FlareConversationHeader
      :identity="{
        id: sdk.activeConversation.value?.channelId || activeTitle,
        title: multiSelectMode ? t('chat.multiSelect', { count: selectedMessageIds.length }) : activeTitle,
        subtitle: multiSelectMode ? undefined : activeSubtitle,
        presence: multiSelectMode ? undefined : peerPresenceStatus,
        typingText: multiSelectMode ? undefined : activeTypingText,
      }"
      :configuration="{ replaceDefaults: true, maxPrimaryActions: 5, compactMaxPrimaryActions: 1 }"
      :actions="headerActions"
      show-back
      @back="back"
      @action="handleHeaderAction"
    />
    </template>

    <!-- The connection itself has the app's one connection notice; this slot is the conversation's own sync. -->
    <template v-if="sdk.messageSyncError.value && sdk.messages.value.length" #notice>
      <FlareStatusBanner
        :text="`${t('chat.messageSyncFailed')} · ${sdk.messageSyncError.value}`"
        tone="danger"
        :action-text="t('chat.syncRetry')"
        @action="syncEmptyChat"
      />
    </template>

    <template v-if="showContentTabs" #toolbar>
      <FlareFilterTabs
        :model-value="chatContentTab"
        :aria-label="t('chat.contentTabsAria')"
        layout="wrap"
        :options="[
          { value: 'messages', label: t('chat.messagesTab'), icon: ChatbubbleEllipsesOutline },
          { value: 'pin', label: t('chat.pinTab'), icon: PinOutline, badge: pinnedCount },
        ]"
        @update:model-value="chatContentTab = $event === 'pin' ? 'pin' : 'messages'"
      />
    </template>

    <template #timeline="{ bottomInset }">
      <PinnedMessageBar
        v-if="showingPinnedTab"
        :items="sdk.pinnedMessages.value"
        @focus="focusPinnedMessage"
      />
      <template v-else>
        <FlareEmptyState
          v-if="!sdk.messages.value.length"
          :title="chatEmptyState.title"
          :description="chatEmptyState.detail"
          :loading="chatEmptyState.loading"
          :tone="chatEmptyState.error ? 'error' : 'normal'"
          icon="chats"
          @pointerdown="dismissMediaPanel"
          v-on="chatEmptyState.loading ? {} : { tap: syncEmptyChat }"
        />
        <MessageList
          v-else
          ref="messageListRef"
          @pointerdown="dismissMediaPanel"
          :conversation-id="sdk.activeConversationId.value"
          :conversation-type="sdk.activeConversation.value?.conversationType"
          :messages="timelineMessages"
          :current-user-id="sdk.currentUserId.value || sdk.form.userId"
          :multi-select-mode="multiSelectMode"
          :selected-ids="selectedMessageIds"
          :loading-older="sdk.loadingOlderMessages.value"
          :has-older="sdk.messageHasMore.value"
          :bottom-inset="bottomInset"
          :menu-config="messageMenuConfig"
          :media-download-states="messageMediaDownloadUiStates"
          @react="reactMessage"
          @edit="editMessage"
          @delete="deleteMessage"
          @pin="pinMessage"
          @mark="markMessage"
          @preview="openPreview"
          @media-action="handleMediaAction"
          @reply="startReply"
          @forward="forwardOne"
          @recall="recallMessage"
          @resend="resendMessage"
          @multi-select="startMultiSelect"
          @toggle-select="toggleSelected"
          @locate-message="locateMessage"
          @at-bottom-change="handleTimelineAtBottomChange"
          @load-older="loadOlderMessages"
        />
      </template>
      <MessageBatchToolbar
        v-if="multiSelectMode"
        :selected-ids="selectedMessageIds"
        :total="selectableMessageIds.length"
        :capabilities="batchCapabilities"
        :busy="operationBusy"
        floating
        @select-all="interactions.selectAll"
        @clear-selection="interactions.clearSelection"
        @action="handleBatchAction"
        @exit="exitMultiSelect"
      />
    </template>

    <template v-if="!multiSelectMode && chatContentTab === 'messages'" #composer>
    <footer
      ref="composerStackRef"
      @mousedown.stop
      @click.stop
    >
      <ComposerEmojiStickerPanel
        v-if="mediaPanelOpen"
        :active-tab="composerMediaTab"
        :can-send="canSendText"
        :sending="sending"
        @insert-emoji="insertEmojiPackKey"
        @send-sticker="onSendStickerFromPanel"
        @send-text="sendText"
        @update:active-tab="setComposerMediaTab"
      />
      <EnhancedComposer
        file-drop-enabled
        @files-drop="handleDroppedFiles"
        :key="`${sdk.activeConversationId.value}:${composerSurfaceKey}`"
        ref="composerRef"
        v-model="composerText"
        :sending="sending"
        :disabled="composerDisabled"
        :read-only="updates.readOnly.value"
        :placeholder="composerPlaceholder"
        :target-name="activeTitle"
        :mention-candidates="composerMentionCandidates"
        toolbar-presentation="expanded"
        :actions="composerAttachActions"
        more-search-visible
        :active-panel="composerPanel"
        :rich-mode="composerRichMode"
        :media-panel-open="mediaPanelOpen"
        :reply-sender="replyMessage?.senderDisplayName"
        :reply-preview="replyMessage ? getMessageText(replyMessage) : ''"
        :editing="Boolean(editingMessageId)"
        :edit-preview="editingPreview"
        :send-voice-handler="sendVoiceRecording"
        @send-voice="handleComposerVoicePayload"
        @toggle-panel="toggleComposerPanel"
        @toggle-rich-mode="composerRichMode = $event"
        @clear-reply="replyMessageId = ''"
        @clear-edit="cancelEditingMessage"
        @build="buildFromAction"
        @send="sendText"
      />
    </footer>
    </template>

    <template #overlays>
    <ForwardModal
      v-model:show="forwardOpen"
      :mode="forwardMode"
      :conversations="forwardConversationSource"
      :messages="selectedMessages"
      :active-conversation-id="sdk.activeConversationId.value"
      :loading="operationBusy"
      @confirm="confirmForward"
    />

    <ComposerPayloadModal
      v-model:show="payloadComposerOpen"
      :op="activeComposerOp"
      :loading="sending"
      @submit="sendComposerPayload"
    />

    <MediaComposerPreviewModal
      v-model:show="mediaPreviewOpen"
      :kind="activeMediaAction?.kind ?? 'image'"
      :items="mediaPreviewItems"
      :loading="sending"
      @cancel="closeMediaPreview"
      @remove="removeMediaPreviewItem"
      @submit="sendMediaPreview"
    />
    </template>
  </ChatWorkspace>
</template>
