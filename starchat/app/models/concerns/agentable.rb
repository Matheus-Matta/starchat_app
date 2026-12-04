module Concerns::Agentable
  extend ActiveSupport::Concern

  DEFAULT_TEMPERATURE = 0.5

  def agent(runtime_configuration: nil, runtime_agent_name: nil)
    model = agent_model
    Agents::Agent.new(
      name: runtime_agent_name || agent_name,
      instructions: ->(context) { agent_instructions(context, runtime_configuration: runtime_configuration) },
      tools: agent_tools,
      model: model,
      response_schema: agent_response_schema,
      **Cosmos::ResponsesConfig.options(model: model, temperature: temperature.presence&.to_f || DEFAULT_TEMPERATURE)
    )
  end

  def agent_instructions(context = nil, prompt_template: template_name, runtime_configuration: nil)
    enhanced_context = runtime_prompt_context(prompt_context, runtime_configuration)

    if context
      state = context.context[:state] || {}
      config = state[:assistant_config] || {}
      enhanced_context = enhanced_context.merge(
        # nil, not {}: an empty hash is truthy in Liquid and would print an empty conversation section.
        conversation: state[:conversation],
        contact: config['feature_contact_attributes'].present? ? state[:contact] : nil,
        can_verify_email: state[:can_verify_email],
        verified_email: state[:verified_email],
        campaign: state[:campaign] || {},
        message_length_limit: state[:message_length_limit],
        catalog_sales_enabled: enhanced_context[:catalog_sales_enabled] && state[:catalog_sales_channel]
      )
    end

    Cosmos::PromptRenderer.render(prompt_template, enhanced_context.with_indifferent_access)
  end

  def agent_model
    route = Llm::FeatureRouter.resolve(feature: 'assistant', account: account)
    return route[:model] if route[:source] == :account_override || account&.feature_enabled?('cosmos_integration_v2')

    installation_model.presence || route[:model]
  end

  private

  def runtime_prompt_context(context, runtime_configuration)
    return context unless runtime_configuration

    runtime_configuration.prompt_context_for(self, context)
  end

  def agent_name
    raise NotImplementedError, "#{self.class} must implement agent_name"
  end

  def template_name
    self.class.name.demodulize.underscore
  end

  def agent_tools
    []  # Default implementation, override if needed
  end

  def installation_model
    InstallationConfig.find_by(name: 'COSMOS_OPEN_AI_MODEL')&.value
  end

  def agent_response_schema
    Cosmos::ResponseSchema
  end

  def prompt_context
    raise NotImplementedError, "#{self.class} must implement prompt_context"
  end
end
