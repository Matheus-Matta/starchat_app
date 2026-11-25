class Cosmos::LabelSuggestionService < Cosmos::BaseTaskService
  pattr_initialize [:account!, :conversation_display_id!]

  def perform
    return { error: I18n.t('cosmos.disabled'), error_code: 403 } unless cosmos_tasks_enabled?

    cached_response = read_from_cache
    return cached_response if cached_response.present?

    # Build content
    content = labels_with_messages
    return nil if content.blank?

    # Make API call
    response = make_api_call(
      feature: 'label_suggestion',
      messages: [
        { role: 'system', content: prompt_from_file('label_suggestion') },
        { role: 'user', content: content }
      ]
    )
    return response if response[:error].present?

    # Clean up response
    result = { message: response[:message] ? response[:message].gsub(/^(label|labels):/i, '') : '' }

    # Cache successful result
    write_to_cache(result)

    result
  end

  private

  def cache_key
    return nil unless conversation

    labels_digest = Digest::SHA256.hexdigest(label_titles.to_json)
    "COSMOS_LABEL_SUGGESTION::#{conversation.id}::#{conversation.last_activity_at.to_f}::#{labels_digest}"
  end

  def read_from_cache
    return nil unless cache_key

    cached = Redis::Alfred.get(cache_key)
    return if cached.blank?

    result = JSON.parse(cached, symbolize_names: true)
    result if result.is_a?(Hash) && result[:message].is_a?(String)
  rescue JSON::ParserError
    nil
  end

  def write_to_cache(response)
    Redis::Alfred.setex(cache_key, response.to_json) if cache_key
  end

  def labels_with_messages
    return nil unless valid_conversation?(conversation)

    labels = label_titles.join(', ')
    messages = format_messages_as_string(start_from: labels.length)

    return nil if messages.blank? || labels.blank?

    "Messages:\n#{messages}\nLabels:\n#{labels}"
  end

  def label_titles
    @label_titles ||= account.labels.order(:title).pluck(:title)
  end

  def format_messages_as_string(start_from: 0)
    messages = conversation_messages(start_from: start_from)
    messages.map do |msg|
      sender_type = msg[:role] == 'user' ? 'Customer' : 'Agent'
      "#{sender_type}: #{msg[:content]}\n"
    end.join
  end

  def valid_conversation?(conversation)
    return false if conversation.nil?
    return false if conversation.messages.incoming.count < 3
    return false if conversation.messages.count > 100
    return false if conversation.messages.count > 20 && !conversation.messages.last.incoming?

    true
  end

  def event_name
    'label_suggestion'
  end

  def use_account_openai_hook?
    true
  end

  def build_follow_up_context?
    false
  end
end
