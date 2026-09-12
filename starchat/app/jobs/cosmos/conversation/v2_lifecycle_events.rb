module Cosmos::Conversation::V2LifecycleEvents
  private

  def v2_generation_errored?
    cosmos_v2_enabled? && @response['error'].present?
  end

  def record_v2_response_completed(message)
    Cosmos::ConversationEvents.response_completed(
      conversation: @conversation,
      assistant: @assistant,
      message: message,
      at: Time.current
    )
  end

  def record_v2_response_failure(reason)
    Cosmos::ConversationEvents.response_failed(conversation: @conversation, assistant: @assistant, reason: reason, at: Time.current)
  end

  def record_v2_failure_handoff(source:)
    Cosmos::ConversationEvents.handed_off(
      conversation: @conversation,
      assistant: @assistant,
      source: source,
      reason_category: :tool_failure,
      at: Time.current
    )
  end
end
