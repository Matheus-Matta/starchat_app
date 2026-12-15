class Cosmos::InboxPendingConversationsResolutionJob < MutexApplicationJob
  COSMOS_INFERENCE_RESOLVE_ACTIVITY_REASON = 'no outstanding questions'.freeze
  COSMOS_INFERENCE_HANDOFF_ACTIVITY_REASON = 'pending clarification from customer'.freeze
  # The scheduler enqueues every five minutes, while an evaluated run makes one LLM call per conversation.
  LOCK_KEY = 'COSMOS_INBOX_PENDING_CONVERSATIONS_RESOLUTION::%<inbox_id>d'.freeze
  LOCK_TIMEOUT = 1.hour
  queue_as :low

  # A run for this inbox is still going; the next scheduled run picks up whatever it leaves.
  discard_on LockAcquisitionError

  def perform(inbox)
    @cosmos_assistant = inbox.cosmos_assistant
    # The scheduler only enqueues inboxes whose assistant auto-resolves, but the assistant can be
    # deleted or reconfigured between the enqueue and this run.
    return if cosmos_assistant.blank? || cosmos_assistant.inactive_conversation_resolution_disabled?

    @inactivity_cutoff_time = Time.current - cosmos_assistant.inactivity_threshold_minutes.minutes
    Current.executed_by = cosmos_assistant

    with_lock(format(LOCK_KEY, inbox_id: inbox.id), LOCK_TIMEOUT) do
      if evaluate_conversation_completion?(inbox.account)
        perform_with_evaluation(inbox)
      else
        perform_time_based(inbox)
      end
    end
  ensure
    Current.reset
  end

  private

  attr_reader :cosmos_assistant, :inactivity_cutoff_time

  def evaluate_conversation_completion?(account)
    account.feature_enabled?('cosmos_tasks') && cosmos_assistant.evaluate_inactive_conversations_before_resolving?
  end

  def perform_time_based(inbox)
    resolvable_pending_conversations(inbox).each do |conversation|
      resolve_time_based_conversation(conversation)
    end
  end

  def perform_with_evaluation(inbox)
    resolvable_pending_conversations(inbox).each do |conversation|
      evaluation = evaluate_conversation(conversation, inbox)
      # The LLM call failed: keep the conversation pending so the next run evaluates it again.
      next if evaluation[:error]
      next unless still_resolvable_after_evaluation?(conversation)

      if evaluation[:complete]
        resolve_conversation(conversation, evaluation[:reason])
      else
        handoff_conversation(conversation, evaluation[:reason])
      end
    end
  end

  def evaluate_conversation(conversation, inbox)
    Cosmos::ConversationCompletionService.new(
      account: inbox.account,
      conversation_display_id: conversation.display_id
    ).perform
  end

  def resolvable_pending_conversations(inbox)
    inbox.conversations.pending
         .where('last_activity_at < ?', inactivity_cutoff_time)
         .limit(Limits::BULK_ACTIONS_LIMIT)
  end

  def inactive_for_initial_action?(conversation) = conversation.last_activity_at < inactivity_cutoff_time

  def still_resolvable_after_evaluation?(conversation)
    conversation.reload
    conversation.pending? && inactive_for_initial_action?(conversation)
  rescue ActiveRecord::RecordNotFound
    false
  end

  def resolve_time_based_conversation(conversation)
    resolved = perform_locked_transition(conversation) do
      create_resolution_message(conversation)
      conversation.resolved!
    end
    record_resolution(conversation, Cosmos::ConversationEvents::Sources::TIME_BASED) if resolved
  rescue ActiveRecord::RecordNotFound
    nil
  end

  def resolve_conversation(conversation, reason)
    resolved = with_inference_activity_context(conversation, COSMOS_INFERENCE_RESOLVE_ACTIVITY_REASON) do
      perform_locked_transition(conversation) do
        conversation.resolved!
        create_private_note(conversation, 'cosmos.auto_resolve.resolved_note', reason)
        create_resolution_message(conversation)
      end
    end
    record_resolution(conversation, Cosmos::ConversationEvents::Sources::INFERENCE) if resolved
  rescue ActiveRecord::RecordNotFound
    nil
  end

  def record_resolution(conversation, source)
    Cosmos::ConversationEvents.resolved(conversation: conversation, assistant: cosmos_assistant, source: source, at: Time.current)
  end

  def handoff_conversation(conversation, reason)
    handed_off = with_inference_activity_context(conversation, COSMOS_INFERENCE_HANDOFF_ACTIVITY_REASON) do
      perform_locked_transition(conversation) do
        conversation.bot_handoff!(dispatch_event: false)
        create_private_note(conversation, 'cosmos.auto_resolve.handoff_note', reason)
        create_handoff_message(conversation)
      end
    end
    return unless handed_off

    conversation.dispatch_bot_handoff_event
    Cosmos::ConversationEvents.handed_off(
      conversation: conversation,
      assistant: cosmos_assistant,
      source: Cosmos::ConversationEvents::Sources::INFERENCE,
      reason_category: :pending_clarification,
      at: Time.current
    )
    send_out_of_office_message_if_applicable(conversation.reload)
  rescue ActiveRecord::RecordNotFound
    nil
  end

  def perform_locked_transition(conversation)
    conversation.with_lock do
      conversation.reload
      next false unless conversation.pending? && inactive_for_initial_action?(conversation)

      yield
      true
    end
  end

  def with_inference_activity_context(conversation, reason, &)
    conversation.with_cosmos_activity_context(reason: reason, reason_type: :inference, &)
  end

  def send_out_of_office_message_if_applicable(conversation)
    # Campaign conversations should never receive OOO templates — the campaign itself
    # serves as the initial outreach, and OOO would be confusing in that context.
    ::MessageTemplates::Template::OutOfOffice.perform_if_applicable(conversation) if conversation.campaign.blank?
  end

  def create_private_note(conversation, translation_key, reason)
    conversation.messages.create!(
      message_type: :outgoing,
      private: true,
      sender: cosmos_assistant,
      account_id: conversation.account_id,
      inbox_id: conversation.inbox_id,
      content: I18n.with_locale(conversation.account.locale) { I18n.t(translation_key, reason: reason) }
    )
  end

  def create_resolution_message(conversation)
    return unless cosmos_assistant.send_inactivity_resolution_message?

    I18n.with_locale(conversation.account.locale) do
      conversation.messages.create!(
        message_type: :outgoing,
        account_id: conversation.account_id,
        inbox_id: conversation.inbox_id,
        content: cosmos_assistant.config['resolution_message'].presence || I18n.t('conversations.activity.auto_resolution_message'),
        sender: cosmos_assistant,
        account_written_content: true
      )
    end
  end

  def create_handoff_message(conversation)
    handoff_message = cosmos_assistant.config['handoff_message']
    return if handoff_message.blank?

    conversation.messages.create!(
      message_type: :outgoing,
      sender: cosmos_assistant,
      account_id: conversation.account_id,
      inbox_id: conversation.inbox_id,
      content: handoff_message,
      preserve_waiting_since: true,
      account_written_content: true
    )
  end
end
