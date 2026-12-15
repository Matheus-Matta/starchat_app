class Cosmos::Conversation::MessageHistoryBuilderService
  RESOLUTION_MARKER = '<conversation_boundary status="resolved" />'.freeze
  # Only the latest messages go to the model, so long threads don't grow the prompt on every turn.
  MAX_MESSAGES = 100
  # A catalog photo Cosmos sent goes to the model as this mark: it needs no copy of the image.
  CATALOG_PHOTO_MARKER = '[Product photo]'.freeze

  pattr_initialize [:conversation!, { limit: MAX_MESSAGES }]

  def perform
    conversation_messages_for_context.filter_map do |message|
      message_hash = message_hash_for_context(message)
      next if message_hash.blank?

      message_hash[:agent_name] = message.additional_attributes['agent_name'] if message.additional_attributes&.dig('agent_name').present?
      message_hash
    end
  end

  private

  def conversation_messages_for_context
    conversation.messages
                .where(private: false, message_type: [:incoming, :outgoing, :activity])
                .not_forwarded
                .reorder(created_at: :desc, id: :desc)
                .limit(limit)
                .includes(attachments: { file_attachment: :blob })
                .reverse
  end

  def message_hash_for_context(message)
    return activity_message_hash(message) if message.message_type == 'activity'
    return if Cosmos::OpenAiMessageBuilderService.ignored_message?(message)

    content = prepare_multimodal_message_content(message)
    return if content.blank?

    {
      content: with_choices(content, message),
      role: determine_role(message)
    }
  end

  # The buttons or list rows a message carried (a row with its price and lead time), after its text in brackets,
  # so the model can match a choice the customer types instead of tapping.
  def with_choices(content, message)
    return content unless message.outgoing?

    attributes = message.content_attributes.to_h
    rows = attributes.dig('catalog_list', 'rows')&.map { |row| [row['title'], (" (#{row['description']})" if row['description'])].join }
    titles = attributes['items']&.pluck('title') || rows
    return content if titles.blank?

    choices = "[#{titles.join(' | ')}]"
    content.is_a?(String) ? "#{content}\n#{choices}" : content + [{ type: 'text', text: choices }]
  end

  def activity_message_hash(message)
    activity = message.content_attributes.to_h['activity'].to_h
    return unless activity['type'] == 'conversation_status_changed' && activity['status'] == 'resolved'

    {
      content: RESOLUTION_MARKER,
      role: 'assistant'
    }
  end

  def determine_role(message)
    message.message_type == 'incoming' ? 'user' : 'assistant'
  end

  def prepare_multimodal_message_content(message)
    if message.outgoing? && message.sender_type == 'Cosmos::Assistant' && !message.deleted
      message_attributes = message.additional_attributes.to_h
      response_parts_attribute = Cosmos::Assistant::ResponseParts::MESSAGE_ATTRIBUTE_KEY
      return Cosmos::Assistant::ResponseParts.new(message_attributes[response_parts_attribute]).plain_text.presence if message_attributes.key?(response_parts_attribute)
    end
    return message.content.presence || CATALOG_PHOTO_MARKER if message.content_attributes.to_h['catalog_generated']

    Cosmos::OpenAiMessageBuilderService.new(message: message).generate_content
  end
end
