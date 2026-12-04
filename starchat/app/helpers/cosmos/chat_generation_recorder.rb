module Cosmos::ChatGenerationRecorder
  include Integrations::LlmInstrumentationConstants

  private

  def record_llm_generation(chat, message)
    return unless StarchatsApp.otel_enabled?
    return unless message.respond_to?(:role) && message.role.to_s == 'assistant'

    # Token counts are what Langfuse uses for cost calculation; the span duration is near zero.
    tracer.in_span("llm.cosmos.#{feature_name}.generation") do |span|
      apply_current_langfuse_attributes(span)
      generation_attributes(chat, message).each { |key, value| span.set_attribute(key, value) if value }
    end
  rescue StandardError => e
    Rails.logger.warn "Failed to record LLM generation: #{e.message}"
  end

  def record_generation_cost(run, message)
    return unless message.respond_to?(:role) && message.role.to_s == 'assistant'

    run.record_cost!(message.cost.total)
  rescue StandardError => e
    begin
      run.record_cost!(nil)
    rescue StandardError => cost_error
      Rails.logger.warn "Failed to mark LLM generation cost incomplete: #{cost_error.message}"
    end
    Rails.logger.warn "Failed to record LLM generation cost: #{e.message}"
  end

  def generation_attributes(chat, message)
    {
      ATTR_GEN_AI_PROVIDER => determine_provider(model),
      ATTR_GEN_AI_REQUEST_MODEL => model,
      ATTR_GEN_AI_REQUEST_TEMPERATURE => temperature,
      ATTR_GEN_AI_USAGE_INPUT_TOKENS => message.tokens.input,
      ATTR_GEN_AI_USAGE_OUTPUT_TOKENS => message.tokens.output,
      ATTR_GEN_AI_USAGE_REASONING_OUTPUT_TOKENS => message.tokens.thinking,
      ATTR_LANGFUSE_OBSERVATION_INPUT => chat.messages[0...-1].map { |m| { role: m.role.to_s, content: m.content.to_s } }.to_json,
      ATTR_LANGFUSE_OBSERVATION_OUTPUT => message.content.to_s,
      format(ATTR_LANGFUSE_OBSERVATION_METADATA, 'generation_stage') => message.tool_call? ? 'tool_call' : 'final_response'
    }.merge(Cosmos::ResponsesConfig.metadata(chat, protocol: llm_protocol).transform_keys do |key|
      format(ATTR_LANGFUSE_OBSERVATION_METADATA, key)
    end.transform_values(&:to_s))
  end
end
