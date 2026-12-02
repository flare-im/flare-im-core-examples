<script setup lang="ts">
import { SearchOutline } from "@flare-im/vue-ui/icon-glyphs";
import {
  FlareEmptyState, FlareFilterTabs, FlareIconButton, FlareSearchBar, FlareSearchResults, FlareStatusBanner,
} from "@flare-im/vue-ui/components";
import { useFlareSdk } from "../sdk/flareSdkContext";
import { useFlareI18n } from "../shared/i18n";
import type { ChatSearchKindValue, useWorkbenchSearch } from "../state/useWorkbenchSearch";

const { search } = defineProps<{ search: ReturnType<typeof useWorkbenchSearch> }>();
const sdk = useFlareSdk();
const { t, locale } = useFlareI18n();
const {
  chatSearchQuery, chatSearchLoading, chatSearchCanSubmit, chatSearchKind, chatSearchKindOptions,
  selectChatSearchKind, chatSearchError, chatSearchSearched, chatSearchGroups, chatSearchLastQuery,
  openSearchItem, searchMessages,
} = search;
</script>

<template>
  <section class="chat-search-panel">
    <fieldset class="chat-search-panel__field" :disabled="!sdk.activeConversationId.value">
      <FlareSearchBar
        v-model="chatSearchQuery"
        :loading="chatSearchLoading"
        :placeholder="t('workbench.searchChatHistory')"
        @submit="chatSearchCanSubmit && searchMessages()"
      />
      <FlareIconButton
        :icon="SearchOutline"
        :ariaLabel="locale.startsWith('en') ? 'Search' : '搜索'"
        variant="solid"
        :disabled="!chatSearchCanSubmit"
        @click="searchMessages"
      />
    </fieldset>
    <FlareFilterTabs
      :model-value="chatSearchKind"
      :options="chatSearchKindOptions"
      layout="wrap"
      :aria-label="t('workbench.searchTypeAria')"
      @change="selectChatSearchKind($event as ChatSearchKindValue)"
    />
    <FlareEmptyState v-if="!sdk.activeConversationId.value"
      :title="t('workbench.noConvSelected')" :description="t('workbench.searchNoContent')" />
    <FlareStatusBanner v-else-if="chatSearchError" :text="chatSearchError" tone="danger"
      :action-text="locale.startsWith('en') ? 'Retry' : '重新搜索'" @action="searchMessages" />
    <FlareStatusBanner v-else-if="chatSearchLoading" :text="t('workbench.searchingTitle')" pulse />
    <FlareEmptyState v-else-if="!chatSearchSearched"
      :title="t('workbench.searchCurrentConvTitle')" :description="t('workbench.searchStartHint')" />
    <FlareSearchResults v-else :groups="chatSearchGroups" :query="chatSearchLastQuery" @open="openSearchItem" />
  </section>
</template>

<style scoped src="../styles/chat-search.css"></style>
