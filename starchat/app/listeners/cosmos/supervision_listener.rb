# Cosmos supervision of the conversations human agents handle: it reviews the public agent
# messages against the supervision rules, once the agent pauses, and drafts a reply when the customer writes.
class Cosmos::SupervisionListener < BaseListener
  def message_created(event)
    message = event.data[:message]
    assistant = message.inbox.cosmos_assistant
    return if assistant.blank? || message.private?

    review_agent_message(message, assistant) if message.outgoing?
    suggest_reply(message, assistant) if message.incoming?
  end

  private

  def review_agent_message(message, assistant)
    return unless Cosmos::Supervision::MessageReviewJob.run_member?(message) && assistant.supervision_enabled?

    Cosmos::Supervision::MessageReviewJob.set(wait: Cosmos::Supervision::MessageReviewJob::REVIEW_DELAY).perform_later(message)
  end

  def suggest_reply(message, assistant)
    conversation = message.conversation
    return unless assistant.auto_reply_suggestion_enabled? && conversation.open? && conversation.assignee_id.present?

    Cosmos::Supervision::AutoReplySuggestionJob.set(wait: Cosmos::Supervision::AutoReplySuggestionJob::DEBOUNCE).perform_later(message)
  end
end
