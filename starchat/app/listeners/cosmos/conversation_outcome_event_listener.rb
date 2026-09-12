class Cosmos::ConversationOutcomeEventListener < BaseListener
  def message_created(event)
    message = event.data[:message]
    Cosmos::ConversationOutcomeTracker.new(conversation: message.conversation).record_human_reply(message: message)
  end

  def cosmos_conversation_handed_off(event)
    tracker(event).record_handoff(at: event.timestamp, reason_category: event.data[:reason_category])
  end

  def conversation_updated(event)
    return unless event.data[:changed_attributes]&.dig('status', 0) == 'resolved'

    tracker(event).record_reopen(at: event.timestamp)
  end

  private

  def tracker(event)
    Cosmos::ConversationOutcomeTracker.new(
      conversation: event.data[:conversation],
      assistant: event.data[:assistant]
    )
  end
end
