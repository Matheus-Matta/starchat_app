module Cosmos::Conversation::MessageBuilder
  QUICK_REPLY_CHANNELS = %w[Channel::Whatsapp Channel::WebWidget].freeze
  # WhatsApp holds 3 reply buttons of 20 characters.
  MAX_QUICK_REPLIES = 3
  QUICK_REPLY_LIMIT = 20
  # WhatsApp rejects a button message whose text is longer than this; such a reply goes as plain text.
  WHATSAPP_BUTTON_BODY_LIMIT = 1024

  private

  def collect_previous_messages
    @conversation
      .messages
      .where(message_type: [:incoming, :outgoing])
      .where(private: false)
      .reorder(created_at: :desc, id: :desc)
      .limit(Cosmos::Conversation::MessageHistoryBuilderService::MAX_MESSAGES)
      .includes(attachments: { file_attachment: :blob })
      .reverse
      .map do |message|
      message_hash = {
        content: prepare_multimodal_message_content(message),
        role: determine_role(message)
      }

      # Include agent_name if present in additional_attributes
      message_hash[:agent_name] = message.additional_attributes['agent_name'] if message.additional_attributes&.dig('agent_name').present?

      message_hash
    end
  end

  def determine_role(message)
    message.message_type == 'incoming' ? 'user' : 'assistant'
  end

  def prepare_multimodal_message_content(message)
    Cosmos::OpenAiMessageBuilderService.new(message: message).generate_content
  end

  def create_messages
    return create_v1_message unless cosmos_v2_enabled?

    # A sales step already sent its message (Cosmos::Tools::CatalogBaseTool#run_step); it stands for the reply.
    return @conversation.messages.find(@response['catalog_message_id']) if catalog_step_sent?

    response_parts = Cosmos::Assistant::ResponseParts.from_response(@response)
    citation_urls = @assistant.trusted_citation_urls(@run_result)
    message_content = response_parts.customer_message_content(citation_urls: citation_urls)
    validate_message_content!(message_content)
    create_outgoing_message(message_content, agent_name: @response['agent_name'], response_parts: response_parts.to_a,
                                             quick_replies: @response['quick_replies'])
  end

  def create_v1_message
    validate_message_content!(@response['response'])
    create_outgoing_message(@response['response'], agent_name: @response['agent_name'])
  end

  def validate_message_content!(content)
    raise ArgumentError, 'Message content cannot be blank' if content.blank?
  end

  def create_outgoing_message(message_content, agent_name: nil, response_parts: nil, preserve_waiting_since: false, quick_replies: nil)
    additional_attrs = {}
    additional_attrs[:agent_name] = agent_name if agent_name.present?
    additional_attrs[Cosmos::Assistant::ResponseParts::MESSAGE_ATTRIBUTE_KEY] = response_parts unless response_parts.nil?

    @conversation.messages.create!(
      message_type: :outgoing,
      account_id: account.id,
      inbox_id: inbox.id,
      sender: @assistant,
      content: message_content,
      additional_attributes: additional_attrs,
      preserve_waiting_since: preserve_waiting_since,
      **quick_reply_attributes(quick_replies, message_content)
    )
  end

  # The choices of a question go as buttons where the channel has them: reply buttons on
  # WhatsApp, options in the website chat.
  def quick_reply_attributes(quick_replies, message_content)
    titles = Array(quick_replies).map { |title| title.to_s.strip.first(QUICK_REPLY_LIMIT) }.compact_blank.uniq.first(MAX_QUICK_REPLIES)
    return {} if titles.empty? || QUICK_REPLY_CHANNELS.exclude?(inbox.channel_type)
    return {} if inbox.channel_type == 'Channel::Whatsapp' && message_content.length > WHATSAPP_BUTTON_BODY_LIMIT

    { content_type: 'input_select', content_attributes: { items: titles.map { |title| { title: title, value: title } } } }
  end
end
