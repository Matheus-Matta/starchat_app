<script setup>
import { computed, ref } from 'vue';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { MESSAGE_TYPE } from 'shared/constants/messages';
import Button from 'dashboard/components-next/button/Button.vue';

// The reply Cosmos drafted on its own after the customer wrote, in a conversation an agent
// handles. It shows while the customer's message is still the latest one.
const props = defineProps({
  conversationId: {
    type: [Number, String],
    required: true,
  },
  inboxType: {
    type: String,
    default: '',
  },
});

const store = useStore();
const lastPublicMessage = useMapGetter('getLastEmailInSelectedChat');
const dismissedIds = ref(new Set());

const suggestion = computed(() => {
  if (lastPublicMessage.value?.message_type !== MESSAGE_TYPE.INCOMING) {
    return null;
  }

  return store.getters['copilotMessages/getRecords'].find(
    record =>
      record.copilot_thread?.thread_type === 'reply_suggestion' &&
      record.copilot_thread?.conversation_id === Number(props.conversationId) &&
      record.message?.reply_suggestion &&
      record.message?.content &&
      record.created_at >= lastPublicMessage.value.created_at &&
      !dismissedIds.value.has(record.id)
  );
});

const insertIntoRichEditor = computed(() =>
  [INBOX_TYPES.WEB, INBOX_TYPES.EMAIL].includes(props.inboxType)
);

const dismiss = () => {
  dismissedIds.value = new Set([...dismissedIds.value, suggestion.value.id]);
};

const useSuggestion = () => {
  const content = suggestion.value.message.content;
  emitter.emit(
    insertIntoRichEditor.value
      ? BUS_EVENTS.INSERT_INTO_RICH_EDITOR
      : BUS_EVENTS.INSERT_INTO_NORMAL_EDITOR,
    content
  );
  dismiss();
};
</script>

<template>
  <div
    v-if="suggestion"
    class="flex flex-col gap-2 mx-3 mt-2 p-3 rounded-lg border border-n-weak bg-n-alpha-1 text-sm"
  >
    <div class="flex items-center gap-1.5 font-medium text-n-slate-12">
      <span class="i-lucide-sparkles size-4 text-n-iris-10" />
      {{ $t('COSMOS.COPILOT.AUTO_REPLY_SUGGESTION.TITLE') }}
    </div>
    <p class="text-n-slate-11 whitespace-pre-line line-clamp-6 mb-0">
      {{ suggestion.message.content }}
    </p>
    <div class="flex gap-2">
      <Button
        :label="$t('COSMOS.COPILOT.AUTO_REPLY_SUGGESTION.USE')"
        xs
        @click="useSuggestion"
      />
      <Button
        :label="$t('COSMOS.COPILOT.AUTO_REPLY_SUGGESTION.DISMISS')"
        xs
        ghost
        slate
        @click="dismiss"
      />
    </div>
  </div>
  <template v-else />
</template>
