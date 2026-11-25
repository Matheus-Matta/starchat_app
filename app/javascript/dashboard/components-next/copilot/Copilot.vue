<script setup>
import { nextTick, ref, watch, computed } from 'vue';
import { useTrack } from 'dashboard/composables';
import { COPILOT_EVENTS } from 'dashboard/helper/AnalyticsHelper/events';
import { useUISettings } from 'dashboard/composables/useUISettings';

import CopilotInput from './CopilotInput.vue';
import CopilotLoader from './CopilotLoader.vue';
import CopilotAgentMessage from './CopilotAgentMessage.vue';
import CopilotAssistantMessage from './CopilotAssistantMessage.vue';
import CopilotThinkingGroup from './CopilotThinkingGroup.vue';
import ToggleCopilotAssistant from './ToggleCopilotAssistant.vue';
import CopilotEmptyState from './CopilotEmptyState.vue';
import SidebarActionsHeader from 'dashboard/components-next/SidebarActionsHeader.vue';
import { useI18n } from 'vue-i18n';

const props = defineProps({
  messages: {
    type: Array,
    default: () => [],
  },
  conversationInboxType: {
    type: String,
    required: true,
  },
  assistants: {
    type: Array,
    default: () => [],
  },
  activeAssistant: {
    type: Object,
    default: () => ({}),
  },
  canSuggestReply: {
    type: Boolean,
    default: true,
  },
  // Admins switch between their Copilot chat and the supervision alerts.
  canSupervise: {
    type: Boolean,
    default: false,
  },
  isSupervisionMode: {
    type: Boolean,
    default: false,
  },
  hasUnseenAlerts: {
    type: Boolean,
    default: false,
  },
  hasSupervisionThread: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits([
  'sendMessage',
  'reset',
  'setAssistant',
  'toggleSupervision',
]);

const { t } = useI18n();

const sendMessage = message => {
  emit('sendMessage', message);
  useTrack(COPILOT_EVENTS.SEND_MESSAGE);
};

const chatContainer = ref(null);

const scrollToBottom = async () => {
  await nextTick();
  if (chatContainer.value) {
    chatContainer.value.scrollTop = chatContainer.value.scrollHeight;
  }
};

const groupedMessages = computed(() => {
  const result = [];
  let thinkingGroup = [];
  props.messages.forEach(message => {
    if (message.message_type === 'assistant_thinking') {
      thinkingGroup.push(message);
    } else {
      if (thinkingGroup.length > 0) {
        result.push({
          id: thinkingGroup[0].id,
          message_type: 'thinking_group',
          messages: thinkingGroup,
        });
        thinkingGroup = [];
      }
      result.push(message);
    }
  });
  if (thinkingGroup.length > 0) {
    result.push({
      id: thinkingGroup[0].id,
      message_type: 'thinking_group',
      messages: thinkingGroup,
    });
  }
  return result;
});

const isLastMessageFromAssistant = computed(
  () => groupedMessages.value.at(-1)?.message_type === 'assistant'
);

const { updateUISettings } = useUISettings();

const closeCopilotPanel = () => {
  updateUISettings({
    is_copilot_panel_open: false,
    is_contact_sidebar_open: false,
  });
};

const handleSidebarAction = action => {
  if (action === 'reset') {
    emit('reset');
  } else if (action === 'supervision') {
    emit('toggleSupervision');
  }
};

const hasAssistants = computed(() => props.assistants.length > 0);
const hasMessages = computed(() => props.messages.length > 0);
const supervisionButton = computed(() => ({
  key: 'supervision',
  icon: props.isSupervisionMode ? 'i-lucide-message-circle' : 'i-lucide-eye',
  color: props.hasUnseenAlerts ? 'ruby' : null,
  tooltip: props.isSupervisionMode
    ? t('COSMOS.COPILOT.SUPERVISION.BACK_TO_CHAT')
    : t('COSMOS.COPILOT.SUPERVISION.OPEN'),
}));

const copilotButtons = computed(() => {
  const buttons = [];
  if (hasMessages.value && !props.isSupervisionMode) {
    buttons.push({
      key: 'reset',
      icon: 'i-lucide-refresh-ccw',
      tooltip: t('COSMOS.COPILOT.RESET'),
    });
  }
  if (props.canSupervise) buttons.push(supervisionButton.value);
  return buttons;
});

const headerTitle = computed(() =>
  props.isSupervisionMode
    ? t('COSMOS.COPILOT.SUPERVISION.TITLE')
    : t('COSMOS.COPILOT.TITLE')
);

// In supervision only an existing alerts thread takes a question.
const canSendMessage = computed(
  () =>
    hasAssistants.value &&
    (!props.isSupervisionMode || props.hasSupervisionThread)
);
watch(
  [() => props.messages],
  () => {
    scrollToBottom();
  },
  { deep: true }
);
</script>

<template>
  <div class="flex flex-col h-full text-sm leading-6 tracking-tight w-full">
    <SidebarActionsHeader
      :title="headerTitle"
      :buttons="copilotButtons"
      @click="handleSidebarAction"
      @close="closeCopilotPanel"
    />
    <div
      ref="chatContainer"
      class="flex-1 flex px-4 py-4 overflow-y-auto items-start"
    >
      <div v-if="hasMessages" class="space-y-6 flex-1 flex flex-col w-full">
        <template v-for="(item, index) in groupedMessages" :key="item.id">
          <CopilotAgentMessage
            v-if="item.message_type === 'user'"
            :message="item.message"
          />
          <CopilotAssistantMessage
            v-else-if="item.message_type === 'assistant'"
            :message="item.message"
            :is-last-message="index === groupedMessages.length - 1"
            :conversation-inbox-type="conversationInboxType"
          />
          <CopilotThinkingGroup
            v-else
            :messages="item.messages"
            :default-collapsed="isLastMessageFromAssistant"
          />
        </template>

        <CopilotLoader v-if="!isLastMessageFromAssistant" />
      </div>
      <div
        v-else-if="isSupervisionMode"
        class="flex flex-col gap-2 w-full text-center text-n-slate-11 mt-10"
      >
        <span class="i-lucide-eye size-6 mx-auto" />
        <p class="font-medium text-n-slate-12">
          {{ $t('COSMOS.COPILOT.SUPERVISION.EMPTY_TITLE') }}
        </p>
        <p>{{ $t('COSMOS.COPILOT.SUPERVISION.EMPTY_DESCRIPTION') }}</p>
      </div>
      <CopilotEmptyState
        v-else
        :has-assistants="hasAssistants"
        :can-suggest-reply="canSuggestReply"
        @use-suggestion="sendMessage"
      />
    </div>

    <div class="mx-3 mt-px mb-2">
      <div class="flex items-center gap-2 justify-between w-full mb-1">
        <ToggleCopilotAssistant
          v-if="assistants.length > 1"
          :assistants="assistants"
          :active-assistant="activeAssistant"
          @set-assistant="$event => emit('setAssistant', $event)"
        />
        <div v-else />
      </div>
      <CopilotInput
        v-if="canSendMessage"
        class="mb-1 w-full"
        @send="sendMessage"
      />
    </div>
  </div>
</template>
