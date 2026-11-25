<script setup>
import { computed, watch, ref, nextTick } from 'vue';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useRoute } from 'vue-router';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';

import DeleteDialog from 'dashboard/components-next/cosmos/pageComponents/DeleteDialog.vue';
import PageLayout from 'dashboard/components-next/cosmos/PageLayout.vue';
import ConnectInboxDialog from 'dashboard/components-next/cosmos/pageComponents/inbox/ConnectInboxDialog.vue';
import InboxCard from 'dashboard/components-next/cosmos/assistant/InboxCard.vue';
import InboxPageEmptyState from 'dashboard/components-next/cosmos/pageComponents/emptyStates/InboxPageEmptyState.vue';

const store = useStore();
const dialogType = ref('');
const route = useRoute();
const assistantUiFlags = useMapGetter('cosmosAssistants/getUIFlags');
const uiFlags = useMapGetter('cosmosInboxes/getUIFlags');
const isFetchingAssistant = computed(() => assistantUiFlags.value.fetchingItem);
const isFetching = computed(() => uiFlags.value.fetchingList);

const cosmosInboxes = useMapGetter('cosmosInboxes/getRecords');

const selectedInbox = ref(null);
const disconnectInboxDialog = ref(null);

const handleDelete = () => {
  disconnectInboxDialog.value.dialogRef.open();
};

const connectInboxDialog = ref(null);

const handleCreate = () => {
  dialogType.value = 'create';
  nextTick(() => connectInboxDialog.value.dialogRef.open());
};
const handleAction = ({ action, id }) => {
  selectedInbox.value = cosmosInboxes.value.find(inbox => id === inbox.id);
  nextTick(() => {
    if (action === 'delete') {
      handleDelete();
    }
  });
};

const handleCreateClose = () => {
  dialogType.value = '';
  selectedInbox.value = null;
};

const assistantId = computed(() => Number(route.params.assistantId));
// Switching assistants cancels the previous fetch so its reply can't
// overwrite the new assistant's inboxes.
const { run: runInboxesRequest } = useAbortableRequest();
watch(
  assistantId,
  id =>
    runInboxesRequest(signal =>
      store.dispatch('cosmosInboxes/get', { assistantId: id, signal })
    ),
  { immediate: true }
);
</script>

<template>
  <PageLayout
    :header-title="$t('COSMOS.INBOXES.HEADER')"
    :button-label="$t('COSMOS.INBOXES.ADD_NEW')"
    :button-policy="['administrator']"
    :is-fetching="isFetchingAssistant || isFetching"
    :is-empty="!cosmosInboxes.length"
    :show-pagination-footer="false"
    :show-know-more="false"
    :feature-flag="FEATURE_FLAGS.COSMOS"
    @click="handleCreate"
  >
    <template #emptyState>
      <InboxPageEmptyState @click="handleCreate" />
    </template>

    <template #body>
      <div class="flex flex-col gap-4">
        <InboxCard
          v-for="cosmosInbox in cosmosInboxes"
          :id="cosmosInbox.id"
          :key="cosmosInbox.id"
          :inbox="cosmosInbox"
          @action="handleAction"
        />
      </div>
    </template>

    <DeleteDialog
      v-if="selectedInbox"
      ref="disconnectInboxDialog"
      :entity="selectedInbox"
      :delete-payload="{
        assistantId: assistantId,
        inboxId: selectedInbox.id,
      }"
      type="Inboxes"
    />

    <ConnectInboxDialog
      v-if="dialogType"
      ref="connectInboxDialog"
      :assistant-id="assistantId"
      :type="dialogType"
      @close="handleCreateClose"
    />
  </PageLayout>
</template>
