# Writes the message Cosmos sends when the customer stops answering: a short question, in the customer's
# language, on whether they still want what they were talking about. Used by Cosmos::InboxFollowUpJob.
class Cosmos::FollowUpMessageService < Cosmos::BaseTaskService
  TRANSCRIPT_MESSAGES = 20

  pattr_initialize [:account!, :conversation!, :attempt!, :limit!]

  def perform
    prompt = Cosmos::PromptRenderer.render('follow_up_message', account_language: account.locale_english_name, attempt: attempt, limit: limit)
    response = make_api_call(feature: 'conversation_completion', messages: [{ role: 'system', content: prompt }, { role: 'user', content: transcript }])
    response[:message].to_s.strip.presence unless response[:error]
  end

  private

  def transcript
    messages = conversation.messages.where(message_type: [:incoming, :outgoing], private: false)
                           .reorder(created_at: :desc, id: :desc).limit(TRANSCRIPT_MESSAGES).reverse
    lines = messages.filter_map do |message|
      content = message.content_for_llm
      "#{message.incoming? ? 'Customer' : 'Store'}: #{content}" if content.present?
    end
    "Conversation transcript:\n#{lines.join("\n")}"
  end

  def event_name
    'cosmos.follow_up_message'
  end

  def build_follow_up_context?
    false
  end
end
