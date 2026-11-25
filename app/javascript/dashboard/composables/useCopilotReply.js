import { ref, computed } from 'vue';
import { useCosmos } from 'dashboard/composables/useCosmos';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { useTrack } from 'dashboard/composables';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { COSMOS_EVENTS } from 'dashboard/helper/AnalyticsHelper/events';
import {
  COSMOS_ERROR_TYPES,
  COSMOS_GENERATION_FAILURE_REASONS,
} from 'dashboard/composables/cosmos/constants';

// Actions that map to REWRITE events (with operation attribute)
const REWRITE_ACTIONS = [
  'improve',
  'fix_spelling_grammar',
  'casual',
  'professional',
  'straightforward',
  'confident',
  'friendly',
  'expand',
  'shorten',
  'rephrase',
  'make_friendly',
  'make_formal',
  'simplify',
];

/**
 * Gets the event key suffix based on action type.
 * @param {string} action - The action type
 * @returns {string} The event key prefix (REWRITE, SUMMARIZE, REPLY_SUGGESTION or PRODUCT_SUGGESTION)
 */
function getEventPrefix(action) {
  if (action === 'summarize') return 'SUMMARIZE';
  if (action === 'reply_suggestion') return 'REPLY_SUGGESTION';
  if (action === 'product_suggestion') return 'PRODUCT_SUGGESTION';
  return 'REWRITE';
}

/**
 * Builds the analytics payload based on action type.
 * @param {string} action - The action type
 * @param {number} conversationId - The conversation ID
 * @param {number} [followUpCount] - Optional follow-up count
 * @returns {Object} The payload object
 */
function buildPayload(action, conversationId, followUpCount = undefined) {
  const payload = { conversationId };

  // Add operation for rewrite actions
  if (REWRITE_ACTIONS.includes(action)) {
    payload.operation = action;
  }

  // Add followUpCount if provided
  if (followUpCount !== undefined) {
    payload.followUpCount = followUpCount;
  }

  return payload;
}

function trackGenerationFailure({
  action,
  conversationId,
  followUpCount = undefined,
  stage,
  reason,
}) {
  useTrack(COSMOS_EVENTS.GENERATION_FAILED, {
    ...buildPayload(action, conversationId, followUpCount),
    stage,
    reason,
  });
}

/**
 * Composable for managing Copilot reply generation state and actions.
 * Extracts copilot-related logic from ReplyBox for cleaner code organization.
 *
 * @returns {Object} Copilot reply state and methods
 */
export function useCopilotReply({ withConversation = true } = {}) {
  const { processEvent, followUp, currentChat } = useCosmos({
    withConversation,
  });
  const { updateUISettings } = useUISettings();

  const showEditor = ref(false);
  const isGenerating = ref(false);
  const isContentReady = ref(false);
  const generatedContent = ref('');
  const followUpContext = ref(null);
  const { run, abort } = useAbortableRequest();

  // Tracking state
  const currentAction = ref(null);
  const followUpCount = ref(0);
  const trackedConversationId = ref(null);

  const conversationId = computed(() =>
    withConversation ? currentChat.value?.id : null
  );

  const isActive = computed(() => showEditor.value || isGenerating.value);
  const isButtonDisabled = computed(
    () => isGenerating.value || !isContentReady.value
  );
  const editorTransitionKey = computed(() =>
    isActive.value ? 'copilot' : 'rich'
  );

  /**
   * Resets all copilot editor state and cancels any ongoing generation.
   * @param {boolean} [trackDismiss=true] - Whether to track dismiss event
   */
  function reset(trackDismiss = true) {
    // Track dismiss event if there was content and we're not accepting
    if (trackDismiss && generatedContent.value && currentAction.value) {
      const eventKey = `${getEventPrefix(currentAction.value)}_DISMISSED`;
      useTrack(
        COSMOS_EVENTS[eventKey],
        buildPayload(
          currentAction.value,
          trackedConversationId.value,
          followUpCount.value
        )
      );
    }

    abort();
    showEditor.value = false;
    isGenerating.value = false;
    isContentReady.value = false;
    generatedContent.value = '';
    followUpContext.value = null;
    currentAction.value = null;
    followUpCount.value = 0;
    trackedConversationId.value = null;
  }

  /**
   * Toggles the copilot editor visibility.
   */
  function toggleEditor() {
    showEditor.value = !showEditor.value;
  }

  /**
   * Marks content as ready (called after transition completes).
   */
  function setContentReady() {
    isContentReady.value = true;
  }

  /**
   * Runs a Cosmos task through the shared abortable request, so a new action,
   * follow-up or reset cancels the request in flight. Resolves null when the
   * request was superseded: the call that replaced it owns the state.
   * @param {Function} request - Receives the AbortSignal and calls useCosmos.
   * @param {Object} failure - Analytics context for failed generations.
   * @returns {Promise<Object|null>} The task result when there is content.
   */
  async function runTask(request, failure) {
    try {
      const result = await run(request, { onAbort: null });
      if (!result || result.errorType === COSMOS_ERROR_TYPES.ABORTED) {
        return null;
      }

      isGenerating.value = false;
      if (result.message) return result;

      trackGenerationFailure({
        ...failure,
        reason:
          result.errorType || COSMOS_GENERATION_FAILURE_REASONS.EMPTY_RESPONSE,
      });
    } catch (error) {
      isGenerating.value = false;
      trackGenerationFailure({
        ...failure,
        reason: error?.name || COSMOS_GENERATION_FAILURE_REASONS.EXCEPTION,
      });
    }
    return null;
  }

  /**
   * Executes a copilot action (e.g., improve, fix grammar).
   * @param {string} action - The action type
   * @param {string} data - The content to process
   */
  async function execute(action, data) {
    if (action === 'ask_copilot') {
      updateUISettings({
        is_contact_sidebar_open: false,
        is_copilot_panel_open: true,
        is_catalog_panel_open: false,
      });
      return;
    }

    // Reset without tracking dismiss (starting new action)
    reset(false);
    isGenerating.value = true;
    currentAction.value = action;
    trackedConversationId.value = conversationId.value;

    const result = await runTask(
      signal => processEvent(action, data, { signal }),
      {
        action,
        conversationId: trackedConversationId.value,
        stage: 'initial',
      }
    );
    if (!result) return;

    generatedContent.value = result.message;
    followUpContext.value = result.followUpContext;
    showEditor.value = true;
    useTrack(
      COSMOS_EVENTS[`${getEventPrefix(action)}_USED`],
      buildPayload(action, trackedConversationId.value)
    );
  }

  /**
   * Sends a follow-up message to refine the current generated content.
   * @param {string} message - The follow-up message from the user
   */
  async function sendFollowUp(message) {
    if (!followUpContext.value || !message.trim()) return;

    isGenerating.value = true;
    isContentReady.value = false;

    useTrack(COSMOS_EVENTS.FOLLOW_UP_SENT, {
      conversationId: trackedConversationId.value,
    });
    followUpCount.value += 1;

    const result = await runTask(
      signal =>
        followUp({
          followUpContext: followUpContext.value,
          message,
          signal,
        }),
      {
        action: currentAction.value,
        conversationId: trackedConversationId.value,
        followUpCount: followUpCount.value,
        stage: 'follow_up',
      }
    );
    if (!result) return;

    generatedContent.value = result.message;
    followUpContext.value = result.followUpContext;
    showEditor.value = true;
  }

  /**
   * Accepts the generated content and returns it.
   * Note: Formatting is automatically stripped by the Editor component's
   * createState function based on the channel's schema.
   * @returns {string} The content ready for the editor
   */
  function accept() {
    const content = generatedContent.value;

    // Track "Applied" event
    if (currentAction.value) {
      const eventKey = `${getEventPrefix(currentAction.value)}_APPLIED`;
      useTrack(
        COSMOS_EVENTS[eventKey],
        buildPayload(
          currentAction.value,
          trackedConversationId.value,
          followUpCount.value
        )
      );
    }

    // Reset state without tracking dismiss
    showEditor.value = false;
    generatedContent.value = '';
    followUpContext.value = null;
    currentAction.value = null;
    followUpCount.value = 0;
    trackedConversationId.value = null;

    return content;
  }

  return {
    showEditor,
    isGenerating,
    isContentReady,
    generatedContent,
    followUpContext,

    isActive,
    isButtonDisabled,
    editorTransitionKey,

    reset,
    toggleEditor,
    setContentReady,
    execute,
    sendFollowUp,
    accept,
  };
}
