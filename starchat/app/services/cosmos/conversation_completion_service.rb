# Evaluates whether an inactive pending conversation is complete and can be auto-resolved.
# Used by InboxPendingConversationsResolutionJob to decide between resolving the
# conversation and handing it off to a human agent.
class Cosmos::ConversationCompletionService < Cosmos::BaseTaskService
  RESPONSE_SCHEMA = Cosmos::ConversationCompletionSchema
  # The evaluation looks at the latest exchange, so the newest messages are enough context.
  TRANSCRIPT_CHARACTER_LIMIT = 20_000

  pattr_initialize [:account!, :conversation_display_id!]

  def perform
    content = format_evaluation_input
    return default_incomplete_response('No messages found') if content.blank?

    response = make_api_call(
      feature: 'conversation_completion',
      messages: [
        { role: 'system', content: Cosmos::PromptRenderer.render('conversation_completion', account_language: account.locale_english_name) },
        { role: 'user', content: content }
      ],
      schema: RESPONSE_SCHEMA
    )

    # A failed call says nothing about the conversation; the caller retries it on the next run.
    return { error: response[:error] } if response[:error].present?

    parse_response(response[:message])
  end

  private

  def format_evaluation_input
    messages = conversation_message_records
    return if messages.blank?

    [
      "Conversation status: #{conversation.status}",
      format_messages_as_string(messages)
    ].join("\n\n")
  end

  def conversation_message_records
    messages = []
    character_count = 0

    conversation.messages
                .where(message_type: [:incoming, :outgoing])
                .where(private: false)
                .reorder(nil)
                .find_each(order: :desc) do |message|
      content = message.content_for_llm
      next if content.blank?

      # A latest message longer than the limit keeps its end, instead of leaving nothing to evaluate.
      content = content.last(TRANSCRIPT_CHARACTER_LIMIT) if messages.empty?
      break if character_count + content.length > TRANSCRIPT_CHARACTER_LIMIT

      messages.prepend({ message: message, content: content })
      character_count += content.length
    end

    messages
  end

  def format_messages_as_string(messages)
    transcript = messages.map do |message_context|
      "#{message_sender_label(message_context[:message])}: #{message_context[:content]}"
    end.join("\n")

    "Conversation transcript:\n#{transcript}"
  end

  def message_sender_label(message)
    return 'Customer' if message.incoming?
    return 'Cosmos' if message.sender_type == 'Cosmos::Assistant'
    return 'Bot' if message.sender_type == 'AgentBot'

    'Assistant'
  end

  def parse_response(message)
    return { error: 'Invalid conversation completion response' } unless message.is_a?(Hash) && [true, false].include?(message['complete'])

    {
      complete: message['complete'] == true,
      reason: message['reason'] || 'No reason provided'
    }
  end

  def default_incomplete_response(reason)
    { complete: false, reason: reason }
  end

  def event_name
    'cosmos.conversation_completion'
  end

  def build_follow_up_context?
    false
  end
end
