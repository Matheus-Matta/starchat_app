module Cosmos::Conversation::MessageBuilder
  QUICK_REPLY_CHANNELS = %w[Channel::Whatsapp Channel::WebWidget].freeze
  # WhatsApp holds 3 reply buttons of 20 characters.
  MAX_QUICK_REPLIES = 3
  QUICK_REPLY_LIMIT = 20
  # WhatsApp rejects a button message whose text is longer than this; such a reply goes as plain text.
  WHATSAPP_BUTTON_BODY_LIMIT = 1024
  # A citation ([[1](url)]), a markdown link ([label](url)) or a bare URL in a reply.
  LINK_PATTERN = %r{\[\[\d+\]\((?<cited>https?://[^\s)]+)\)\]|\[(?<label>[^\]\n]+)\]\((?<linked>https?://[^\s)]+)\)|(?<bare>https?://[^\s<>()\[\]]+)}
  URL_TRAILING_PUNCTUATION = /[.,;:!?]+\z/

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

    media = staged_media
    # A sales step already sent its message (Cosmos::Tools::CatalogBaseTool#run_step); it stands for the reply,
    # and the photos or cards shown in the same run follow it.
    if catalog_step_sent?
      send_in_order(media)
      return @conversation.messages.find(@response['catalog_message_id'])
    end

    response_parts = Cosmos::Assistant::ResponseParts.from_response(@response)
    citation_urls = @assistant.trusted_citation_urls(@run_result)
    return create_part_messages(media, response_parts, citation_urls) if response_parts.to_a.many?

    message_content = response_parts.customer_message_content(citation_urls: citation_urls)
    # The photos or cards stand for the reply when the model wrote nothing with them.
    return send_in_order(media).last if message_content.blank? && media.any?

    validate_message_content!(message_content)
    reply = { agent_name: @response['agent_name'], response_parts: response_parts.to_a, quick_replies: @response['quick_replies'] }
    return create_outgoing_message(message_content, **reply) if media.empty?

    create_messages_with_media(media, message_content, reply)
  end

  # The photos and product cards the catalog tools showed go first, then the text and its buttons, one after
  # another: a single photo or card carries them itself, while with more the text goes alone after them.
  def create_messages_with_media(media, message_content, reply)
    message = (media.one? && reply_on_media(media.first, message_content, reply)) ||
              create_outgoing_message(message_content, **reply, skip_external_send: true)
    send_in_order((media + [message]).uniq)
    message
  end

  # One message per subject: each part of the reply goes on its own after the photos and cards, and the
  # buttons go with the last. Each message keeps its own part, so the history reads them as they were sent.
  def create_part_messages(media, response_parts, citation_urls)
    parts = response_parts.to_a
    messages = parts.each_with_index.map do |part, index|
      part_response = Cosmos::Assistant::ResponseParts.new([part])
      create_outgoing_message(part_response.customer_message_content(citation_urls: citation_urls),
                              agent_name: @response['agent_name'], response_parts: part_response.to_a,
                              quick_replies: (@response['quick_replies'] if index == parts.size - 1), skip_external_send: true)
    end
    send_in_order(media + messages).last
  end

  def staged_media
    return [] if @response['catalog_media'].blank?

    Catalog::ReplyMediaService.new(conversation: @conversation, sender: @assistant, media: @response['catalog_media']).perform
  end

  # Saved without being sent, the messages go out one after another once the reply is committed.
  def send_in_order(messages)
    ids = messages.map(&:id)
    ActiveRecord.after_all_transactions_commit { Catalog::SendRepliesInOrderJob.perform_later(ids) } if ids.any?
    messages
  end

  # On WhatsApp Cloud the text goes as the caption of a photo, or under the product line of a card, with the
  # buttons below; a card keeps its Add button first. A native product message or a text list can't carry them.
  def reply_on_media(message, message_content, reply)
    card = message.content_attributes['catalog_add']
    return unless Catalog.sales_channel?(inbox) && (card || message.attachments.any?)

    content = card ? "#{message.content}\n\n#{message_content}" : message_content
    return if content.length > WHATSAPP_BUTTON_BODY_LIMIT || link_button(message_content)

    titles = quick_reply_titles(reply[:quick_replies])
    titles = titles.reject { |title| title.casecmp?(card['button']) }.first(MAX_QUICK_REPLIES - 1) if card
    message.content_type = 'input_select' if titles.any? && !card
    message.content_attributes['items'] = quick_reply_items(titles) if titles.any?
    message.update!(content: content, additional_attributes: reply_attributes(reply[:agent_name], reply[:response_parts]))
    message
  end

  def create_v1_message
    validate_message_content!(@response['response'])
    create_outgoing_message(@response['response'], agent_name: @response['agent_name'])
  end

  def validate_message_content!(content)
    raise ArgumentError, 'Message content cannot be blank' if content.blank?
  end

  def create_outgoing_message(message_content, agent_name: nil, response_parts: nil, preserve_waiting_since: false, quick_replies: nil,
                              skip_external_send: false, account_written_content: false)
    attributes = quick_reply_attributes(quick_replies, message_content)
    message_content, attributes = link_button(message_content) || [message_content, attributes] if attributes.empty?
    @conversation.messages.create!(
      message_type: :outgoing,
      account_id: account.id,
      inbox_id: inbox.id,
      sender: @assistant,
      content: message_content,
      additional_attributes: reply_attributes(agent_name, response_parts),
      preserve_waiting_since: preserve_waiting_since,
      skip_external_send: skip_external_send,
      account_written_content: account_written_content,
      **attributes
    )
  end

  def reply_attributes(agent_name, response_parts)
    additional_attrs = {}
    additional_attrs[:agent_name] = agent_name if agent_name.present?
    additional_attrs[Cosmos::Assistant::ResponseParts::MESSAGE_ATTRIBUTE_KEY] = response_parts unless response_parts.nil?
    additional_attrs
  end

  # The choices of a question go as buttons where the channel has them: reply buttons on
  # WhatsApp, options in the website chat.
  def quick_reply_attributes(quick_replies, message_content)
    titles = quick_reply_titles(quick_replies)
    return {} if titles.empty? || QUICK_REPLY_CHANNELS.exclude?(inbox.channel_type)
    return {} if inbox.channel_type == 'Channel::Whatsapp' && message_content.length > WHATSAPP_BUTTON_BODY_LIMIT

    { content_type: 'input_select', content_attributes: { items: quick_reply_items(titles) } }
  end

  # On WhatsApp Cloud a reply with one link sends it as a link button below the text. A reply with buttons
  # to answer, or with several links, keeps them in the text: a WhatsApp message carries one kind of button.
  def link_button(message_content)
    return unless Catalog.sales_channel?(inbox)

    matches = message_content.to_enum(:scan, LINK_PATTERN).map { Regexp.last_match }
    urls = matches.map { |match| (match[:cited] || match[:linked] || match[:bare]).sub(URL_TRAILING_PUNCTUATION, '') }.uniq
    return unless urls.one?

    text = matches.reduce(message_content) { |remaining, match| remaining.sub(match[0], match[:label].to_s) }.gsub(/[ \t]+$/, '').strip
    return if text.blank? || text.length > WHATSAPP_BUTTON_BODY_LIMIT

    display_text = I18n.with_locale(account.locale) { I18n.t('cosmos.reply.link_button') }
    [text, { content_attributes: { cta_url: { url: urls.first, display_text: display_text } } }]
  end

  def quick_reply_titles(quick_replies)
    Array(quick_replies).map { |title| title.to_s.strip.first(QUICK_REPLY_LIMIT) }.compact_blank.uniq.first(MAX_QUICK_REPLIES)
  end

  def quick_reply_items(titles)
    titles.map { |title| { title: title, value: title } }
  end
end
