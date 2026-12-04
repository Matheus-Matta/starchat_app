<script setup>
import { ref, computed, onMounted, watch } from 'vue';
import { useAlert } from 'dashboard/composables';
import { useEmitter } from 'dashboard/composables/emitter';
import { useStore } from 'dashboard/composables/store';
import Copilot from 'dashboard/components-next/copilot/Copilot.vue';
import { useMapGetter } from 'dashboard/composables/store';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useWindowSize } from '@vueuse/core';
import { vOnClickOutside } from '@vueuse/components';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import wootConstants from 'dashboard/constants/globals';
import { MESSAGE_TYPE } from 'shared/constants/messages';
import { useI18n } from 'vue-i18n';
import { frontendURL } from 'dashboard/helper/URLHelper';
import CopilotThreadsAPI from 'dashboard/api/cosmos/copilotThreads';
import CopilotMessagesAPI from 'dashboard/api/cosmos/copilotMessages';
import { BUS_EVENTS } from 'shared/constants/busEvents';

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

const isLoadingSelectedThread = ref(false);
// The conversation the open thread last answered about. A workflow thread stays open across conversations, so its
// suggested reply can only be used in the conversation it was written for.
const threadConversationId = ref(null);
const canUseReply = computed(
  () => threadConversationId.value === currentChat.value?.id
);
const threads = ref([]);
const historyPage = ref(0);
const hasMoreThreads = ref(false);
const isLoadingThreads = ref(false);
let accountVersion = 0;
let selectionVersion = 0;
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
const isCopilotAvailable = computed(() =>
  isFeatureEnabledonAccount.value(currentAccountId.value, FEATURE_FLAGS.COSMOS)
);

const selectedThread = computed(() =>
  threads.value.find(thread => thread.id === selectedCopilotThreadId.value)
);

const activeAssistant = computed(() => {
  if (selectedThread.value?.assistant) return selectedThread.value.assistant;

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
  const { is_copilot_panel_open: isCopilotPanelOpen } = uiSettings.value;
  return (
    isCopilotAvailable.value &&
    isCopilotPanelOpen &&
    !uiFlags.value.fetchingList
  );
});

const isWorkflowsEnabled = computed(() =>
  isFeatureEnabledonAccount.value(
    currentAccountId.value,
    FEATURE_FLAGS.COPILOT_WORKFLOWS
  )
);

const handleReset = () => {
  selectionVersion += 1;
  selectedCopilotThreadId.value = null;
  threadConversationId.value = null;
  isLoadingSelectedThread.value = false;
};

// A workflow thread works across conversations, and its answers and approval cards link to them, so opening one
// keeps the thread. Otherwise a thread is about the conversation it was started in.
watch(
  () => currentChat.value?.id,
  () => {
    if (!isWorkflowsEnabled.value) handleReset();
  }
);

// Events sent while the cable was down are lost, so the open thread is read again from the server.
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, () => {
  if (!selectedCopilotThreadId.value) return;
  store.dispatch('copilotMessages/fetchThread', {
    threadId: selectedCopilotThreadId.value,
  });
});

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

const loadThreads = async (page = 1) => {
  const version = accountVersion;
  const accountId = currentAccountId.value;
  const threadIdsAtRequestStart = new Set(
    threads.value.map(thread => thread.id)
  );
  isLoadingThreads.value = true;

  try {
    const { data } = await CopilotThreadsAPI.get({ page });
    if (
      version !== accountVersion ||
      Number(accountId) !== Number(currentAccountId.value)
    ) {
      return;
    }

    const responseIds = new Set(data.payload.map(thread => thread.id));
    if (page === 1) {
      const threadsCreatedWhileLoading = threads.value.filter(
        thread =>
          !threadIdsAtRequestStart.has(thread.id) && !responseIds.has(thread.id)
      );
      threads.value = [...threadsCreatedWhileLoading, ...data.payload];
    } else {
      const knownIds = new Set(threads.value.map(thread => thread.id));
      threads.value = [
        ...threads.value,
        ...data.payload.filter(thread => !knownIds.has(thread.id)),
      ];
    }
    historyPage.value = page;
    hasMoreThreads.value = threads.value.length < data.meta.total_count;
  } catch (error) {
    if (version === accountVersion) useAlert(error.message);
  } finally {
    if (version === accountVersion) isLoadingThreads.value = false;
  }
};

const selectThread = async thread => {
  selectionVersion += 1;
  const version = selectionVersion;
  const currentVersion = accountVersion;
  const previousThreadId = selectedCopilotThreadId.value;
  const previousConversationId = threadConversationId.value;
  selectedCopilotThreadId.value = thread.id;
  threadConversationId.value = currentChat.value?.id;
  isLoadingSelectedThread.value = true;

  try {
    await store.dispatch('copilotMessages/fetchThread', {
      threadId: thread.id,
    });
  } catch (error) {
    if (selectionVersion === version && accountVersion === currentVersion) {
      selectedCopilotThreadId.value = previousThreadId;
      threadConversationId.value = previousConversationId;
      useAlert(error.message);
    }
  } finally {
    if (selectionVersion === version && accountVersion === currentVersion) {
      isLoadingSelectedThread.value = false;
    }
  }
};

watch(
  [currentAccountId, isCopilotAvailable],
  ([, isAvailable]) => {
    accountVersion += 1;
    selectionVersion += 1;
    selectedCopilotThreadId.value = null;
    isLoadingSelectedThread.value = false;
    threads.value = [];
    historyPage.value = 0;
    hasMoreThreads.value = false;
    isLoadingThreads.value = false;
    if (isAvailable) loadThreads();
  },
  { immediate: true }
);

const sendMessage = async payload => {
  if (isLoadingSelectedThread.value) return;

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
      const conversationId = currentChat.value?.id;
      await store.dispatch('copilotMessages/create', {
        assistant_id: activeAssistant.value.id,
        conversation_id: conversationId,
        threadId: selectedCopilotThreadId.value,
        message,
      });
      threadConversationId.value = conversationId;
    } else {
      const currentVersion = accountVersion;
      const accountId = currentAccountId.value;
      const conversationId = currentChat.value?.id;
      const response = await store.dispatch('copilotThreads/create', {
        assistant_id: activeAssistant.value.id,
        conversation_id: conversationId,
        message,
        ...(requestType && { request_type: requestType }),
      });
      if (
        currentVersion !== accountVersion ||
        Number(accountId) !== Number(currentAccountId.value)
      ) {
        return;
      }
      if (
        isWorkflowsEnabled.value ||
        currentChat.value?.id === conversationId
      ) {
        selectedCopilotThreadId.value = response.id;
        threadConversationId.value = conversationId;
      }
      if (!threads.value.some(thread => thread.id === response.id)) {
        threads.value.unshift(response);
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
      :threads="threads"
      :selected-thread-id="selectedCopilotThreadId"
      :has-more-threads="hasMoreThreads"
      :is-loading-threads="isLoadingThreads"
      :is-loading-selected-thread="isLoadingSelectedThread"
      :can-suggest-reply="canSuggestReply"
      :can-supervise="isAdmin"
      :is-supervision-mode="isSupervisionMode"
      :has-unseen-alerts="hasUnseenAlerts"
      :has-supervision-thread="!!supervisionThreadId"
      :can-use-reply="canUseReply"
      @set-assistant="setAssistant"
      @send-message="sendMessage"
      @select-thread="selectThread"
      @load-more-threads="loadThreads(historyPage + 1)"
      @reset="handleReset"
      @toggle-supervision="toggleSupervision"
    />
  </div>
  <template v-else />
</template>
