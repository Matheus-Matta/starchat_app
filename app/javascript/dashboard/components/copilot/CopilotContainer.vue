<script setup>
import { ref, computed, onMounted, watch } from 'vue';
import { useAlert } from 'dashboard/composables';
import { useStore } from 'dashboard/composables/store';
import Copilot from 'dashboard/components-next/copilot/Copilot.vue';
import { useMapGetter } from 'dashboard/composables/store';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useConfig } from 'dashboard/composables/useConfig';
import { useWindowSize } from '@vueuse/core';
import { vOnClickOutside } from '@vueuse/components';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import wootConstants from 'dashboard/constants/globals';
import { MESSAGE_TYPE } from 'shared/constants/messages';
import { useI18n } from 'vue-i18n';
import { frontendURL } from 'dashboard/helper/URLHelper';
import CopilotThreadsAPI from 'dashboard/api/cosmos/copilotThreads';
import CopilotMessagesAPI from 'dashboard/api/cosmos/copilotMessages';

defineProps({
  conversationInboxType: {
    type: String,
    default: '',
  },
});

const store = useStore();
const { t } = useI18n();
// Alerts created before the dashboard loaded were already seen, or are in the thread.
const loadedAt = Math.floor(Date.now() / 1000);
const POPUP_DURATION = 10000;
const { uiSettings, updateUISettings } = useUISettings();
const { width: windowWidth } = useWindowSize();

const currentUser = useMapGetter('getCurrentUser');
const assistants = useMapGetter('cosmosAssistants/getRecords');
const uiFlags = useMapGetter('cosmosAssistants/getUIFlags');
const inboxAssistant = useMapGetter('getCopilotAssistant');
const currentChat = useMapGetter('getSelectedChat');
const lastPublicMessage = useMapGetter('getLastEmailInSelectedChat');

const canSuggestReply = computed(
  () => lastPublicMessage.value?.message_type === MESSAGE_TYPE.INCOMING
);

const isSmallScreen = computed(
  () => windowWidth.value < wootConstants.SMALL_SCREEN_BREAKPOINT
);

const selectedCopilotThreadId = ref(null);

// Supervision: admins read here the alerts Cosmos writes when an agent message breaks the
// supervision rules, and can ask Cosmos about them in the same thread.
const currentRole = useMapGetter('getCurrentRole');
const isAdmin = computed(() => currentRole.value === 'administrator');
const isSupervisionMode = ref(false);
const supervisionThreadId = ref(null);
const hasUnseenAlerts = ref(false);

const messages = computed(() =>
  store.getters['copilotMessages/getMessagesByThreadId'](
    isSupervisionMode.value
      ? supervisionThreadId.value
      : selectedCopilotThreadId.value
  )
);

const currentAccountId = useMapGetter('getCurrentAccountId');
const isFeatureEnabledonAccount = useMapGetter(
  'accounts/isFeatureEnabledonAccount'
);

const activeAssistant = computed(() => {
  const preferredId = uiSettings.value.preferred_cosmos_assistant_id;

  // If the user has selected a specific assistant, it takes first preference for Copilot.
  if (preferredId) {
    const preferredAssistant = assistants.value.find(a => a.id === preferredId);
    // Return the preferred assistant if found, otherwise continue to next cases
    if (preferredAssistant) return preferredAssistant;
  }

  // If the above is not available, the assistant connected to the inbox takes preference.
  if (inboxAssistant.value) {
    const inboxMatchedAssistant = assistants.value.find(
      a => a.id === inboxAssistant.value.id
    );
    if (inboxMatchedAssistant) return inboxMatchedAssistant;
  }
  // If neither of the above is available, the first assistant in the account takes preference.
  return assistants.value[0];
});

const closeCopilotPanel = () => {
  if (isSmallScreen.value && uiSettings.value?.is_copilot_panel_open) {
    updateUISettings({
      is_contact_sidebar_open: false,
      is_copilot_panel_open: false,
    });
  }
};

const setAssistant = async assistant => {
  await updateUISettings({
    preferred_cosmos_assistant_id: assistant.id,
  });
};

const shouldShowCopilotPanel = computed(() => {
  const isCosmosEnabled = isFeatureEnabledonAccount.value(
    currentAccountId.value,
    FEATURE_FLAGS.COSMOS
  );
  const { is_copilot_panel_open: isCopilotPanelOpen } = uiSettings.value;
  return isCosmosEnabled && isCopilotPanelOpen && !uiFlags.value.fetchingList;
});

const handleReset = () => {
  selectedCopilotThreadId.value = null;
};

watch(() => currentChat.value?.id, handleReset);

const loadSupervisionThread = async () => {
  if (!activeAssistant.value) return;
  try {
    const { data } = await CopilotThreadsAPI.getSupervisionThread(
      activeAssistant.value.id
    );
    const thread = data.payload?.[0];
    supervisionThreadId.value = thread?.id || null;
    if (!thread) return;

    const { data: messagesData } = await CopilotMessagesAPI.get(thread.id);
    messagesData.payload.forEach(message =>
      store.dispatch('copilotMessages/upsert', message)
    );
  } catch (error) {
    useAlert(error.message);
  }
};

const toggleSupervision = () => {
  isSupervisionMode.value = !isSupervisionMode.value;
  if (!isSupervisionMode.value) return;

  hasUnseenAlerts.value = false;
  loadSupervisionThread();
};

watch(
  () => activeAssistant.value?.id,
  () => {
    if (isSupervisionMode.value) loadSupervisionThread();
  }
);

// A new alert arrives over the websocket: flag it unless the admin is reading the alerts.
const latestSupervisionAlert = computed(() =>
  store.getters['copilotMessages/getRecords']
    .filter(
      record =>
        record.copilot_thread?.thread_type === 'supervision' &&
        record.message_type === 'assistant'
    )
    .reduce(
      (latest, record) => (record.id > (latest?.id || 0) ? record : latest),
      null
    )
);

// Warns the admin at once, wherever they are in the dashboard, without them asking.
const popUpAlert = ({ conversation_id: conversationId, agent_name: agent }) => {
  useAlert(t('COSMOS.COPILOT.SUPERVISION.POPUP', { agent, conversationId }), {
    type: 'link',
    to: frontendURL(
      `accounts/${currentAccountId.value}/conversations/${conversationId}`
    ),
    message: t('COSMOS.COPILOT.SUPERVISION.VIEW_CONVERSATION'),
    duration: POPUP_DURATION,
  });
};

watch(latestSupervisionAlert, (alert, previous) => {
  if (!alert || alert.id === previous?.id) return;

  supervisionThreadId.value ||= alert.copilot_thread.id;
  if (alert.created_at < loadedAt) return;

  if (!isSupervisionMode.value) hasUnseenAlerts.value = true;
  if (alert.message?.supervision?.popup) popUpAlert(alert.message.supervision);
});

const sendMessage = async payload => {
  const message = typeof payload === 'string' ? payload : payload.message;
  const requestType =
    typeof payload === 'string' ? undefined : payload.requestType;

  try {
    if (isSupervisionMode.value) {
      if (!supervisionThreadId.value) return;
      await store.dispatch('copilotMessages/create', {
        assistant_id: activeAssistant.value.id,
        threadId: supervisionThreadId.value,
        message,
      });
    } else if (selectedCopilotThreadId.value) {
      await store.dispatch('copilotMessages/create', {
        assistant_id: activeAssistant.value.id,
        conversation_id: currentChat.value?.id,
        threadId: selectedCopilotThreadId.value,
        message,
      });
    } else {
      const conversationId = currentChat.value?.id;
      const response = await store.dispatch('copilotThreads/create', {
        assistant_id: activeAssistant.value.id,
        conversation_id: conversationId,
        message,
        ...(requestType && { request_type: requestType }),
      });
      if (currentChat.value?.id === conversationId) {
        selectedCopilotThreadId.value = response.id;
      }
    }
  } catch (error) {
    useAlert(error.message);
  }
};

onMounted(() => {
  store.dispatch('cosmosAssistants/get');
});
</script>

<template>
  <div
    v-if="shouldShowCopilotPanel"
    v-on-click-outside="() => closeCopilotPanel()"
    class="bg-n-surface-2 h-full overflow-hidden flex-col fixed top-0 ltr:right-0 rtl:left-0 z-40 w-full max-w-sm transition-transform duration-300 ease-in-out md:static md:w-[320px] md:min-w-[320px] ltr:border-l rtl:border-r border-n-weak 2xl:min-w-[360px] 2xl:w-[360px] shadow-lg md:shadow-none"
    :class="[
      {
        'md:flex': shouldShowCopilotPanel,
        'md:hidden': !shouldShowCopilotPanel,
      },
    ]"
  >
    <Copilot
      :messages="messages"
      :support-agent="currentUser"
      :conversation-inbox-type="conversationInboxType"
      :assistants="assistants"
      :active-assistant="activeAssistant"
      :can-suggest-reply="canSuggestReply"
      :can-supervise="isAdmin"
      :is-supervision-mode="isSupervisionMode"
      :has-unseen-alerts="hasUnseenAlerts"
      :has-supervision-thread="!!supervisionThreadId"
      @set-assistant="setAssistant"
      @send-message="sendMessage"
      @reset="handleReset"
      @toggle-supervision="toggleSupervision"
    />
  </div>
  <template v-else />
</template>
