class Llm::BaseAiService
  DEFAULT_MODEL = Llm::Config::DEFAULT_MODEL
  DEFAULT_TEMPERATURE = 1.0

  attr_reader :model, :temperature

  def initialize(feature: nil, account: nil, fallback_model: nil)
    @llm_feature = feature
    @llm_account = account
    @fallback_model = fallback_model

    Llm::Config.initialize!
    setup_model
    setup_temperature
  end

  def chat(model: @model, temperature: @temperature, thinking: nil, feature: @llm_feature, **)
    options = Cosmos::ResponsesConfig.options(model: model, temperature: temperature, feature: feature)
    thinking ||= options[:thinking]
    llm_chat = track_usage(RubyLLM.chat(model: model, context: Llm::Config.context_for(@llm_account), **options.slice(:protocol), **))
    llm_chat.with_thinking(**thinking) if thinking
    return llm_chat if options[:temperature].nil? || (thinking && thinking[:effort] != :none)

    llm_chat.with_temperature(options[:temperature])
  end

  def json_chat(model: @model, feature: @llm_feature, temperature: @temperature)
    llm_chat = chat(model: model, feature: feature, temperature: temperature)
    options = Cosmos::ResponsesConfig.options(model: model, temperature: temperature, feature: feature)
    format = { type: 'json_object' }
    # Responses JSON mode requires a JSON instruction in input, even when instructions already specify the output format.
    llm_chat.add_message(role: :user, content: 'Respond with valid JSON.') if options[:protocol] == :responses
    llm_chat.with_provider_options(Cosmos::ResponsesConfig.json_format_options(protocol: options[:protocol], format: format))
  end

  private

  def llm_instrumentation_params(params)
    feature = params[:llm_feature] || @llm_feature
    options = Cosmos::ResponsesConfig.options(model: params[:model], temperature: params[:temperature], feature: feature)
    metadata = Cosmos::ResponsesConfig.request_metadata(model: params[:model], feature: feature)
    params.merge(temperature: options[:temperature], metadata: params[:metadata].to_h.merge(metadata))
  end

  def track_usage(llm_chat)
    return llm_chat unless @llm_account

    Llm::UsageTracker.track_chat(llm_chat, account: @llm_account, feature: usage_feature(@llm_feature))
  end

  def usage_feature(feature)
    feature.presence || self.class.name.underscore
  end

  def sanitize_json_response(content)
    return nil if content.nil?

    # Upstream's form: handles any ```lang fence, not just ```json.
    content.strip.sub(/\A```(?:\w*)\s*\n?/, '').sub(/\n?\s*```\s*\z/, '').strip
  end

  def setup_model
    route = feature_route
    return @model = route[:model] if account_override_route?(route) || cosmos_v2_assistant?

    @model = @fallback_model.presence || installation_model.presence || route&.dig(:model) || DEFAULT_MODEL
  end

  def feature_route
    return if @llm_feature.blank?

    Llm::FeatureRouter.resolve(feature: @llm_feature, account: @llm_account)
  end

  def account_override_route?(route)
    route&.dig(:source) == :account_override
  end

  def cosmos_v2_assistant?
    @llm_feature.to_s == 'assistant' && @llm_account&.feature_enabled?('cosmos_integration_v2')
  end

  def installation_model
    InstallationConfig.find_by(name: 'COSMOS_OPEN_AI_MODEL')&.value
  end

  def setup_temperature
    @temperature = DEFAULT_TEMPERATURE
  end
end
