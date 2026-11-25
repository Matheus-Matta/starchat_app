module Cosmos::ChatResponseHelper
  include Integrations::LlmInstrumentationConstants

  private

  def build_response(response)
    Rails.logger.debug { "#{self.class.name} Assistant: #{@assistant.id}, Received response #{response}" }

    parsed = parse_json_response(response.content)
    apply_credit_usage_metadata(parsed)

    persist_message(parsed, 'assistant')
    parsed
  end

  def parse_json_response(content)
    content = sanitize_json_response(content)
    parsed = JSON.parse(content.to_s)
    return parsed if parsed.is_a?(Hash)

    {}
  rescue JSON::ParserError => e
    Rails.logger.error "#{self.class.name} Assistant: #{@assistant.id}, Error parsing JSON response: #{e.message}"
    plain_text_response(content)
  end

  # Copilot reads `content` and the assistant reads `response`. A plain-text answer still
  # reaches the customer; broken JSON doesn't, so the assistant hands off instead of sending it.
  def plain_text_response(content)
    text = content.to_s.strip
    return {} if text.blank? || text.start_with?('{', '[')

    feature_name == 'copilot' ? { 'content' => text } : { 'response' => text }
  end

  def apply_credit_usage_metadata(parsed_response)
    return unless cosmos_v1_assistant?

    OpenTelemetry::Trace.current_span.set_attribute(
      format(ATTR_LANGFUSE_METADATA, 'credit_used'),
      credit_used_for_response?(parsed_response).to_s
    )
  rescue StandardError => e
    Rails.logger.warn "#{self.class.name} Assistant: #{@assistant.id}, Failed to set credit usage metadata: #{e.message}"
  end

  def credit_used_for_response?(parsed_response)
    response = parsed_response['response']

    # The classifier can still decide to hand off after this trace is written.
    # Actual response usage is charged later in ResponseBuilderJob, so billing stays correct.
    response.present? && response != 'conversation_handoff' && parsed_response['action'] != 'handoff'
  end

  def cosmos_v1_assistant?
    feature_name == 'assistant' && !@assistant.account.feature_enabled?('cosmos_integration_v2')
  end

  def persist_thinking_message(tool_call)
    return if @copilot_thread.blank?

    tool_name = tool_call.name.to_s
    persist_message({ 'content' => I18n.t('cosmos.copilot.using_tool', function_name: tool_name), 'function_name' => tool_name },
                    'assistant_thinking')
  end

  def persist_tool_completion
    return if @copilot_thread.blank?

    tool_call = @pending_tool_calls&.pop
    return unless tool_call

    tool_name = tool_call.name.to_s
    persist_message({ 'content' => I18n.t('cosmos.copilot.completed_tool_call', function_name: tool_name), 'function_name' => tool_name },
                    'assistant_thinking')
  end
end
