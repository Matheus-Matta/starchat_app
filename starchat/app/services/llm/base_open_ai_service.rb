class Llm::BaseOpenAiService < Llm::BaseAiService
  include Integrations::LlmInstrumentation

  DEFAULT_MODEL = 'gpt-4o-mini'.freeze
  attr_reader :client, :model

  # Accepts the same routing arguments as the parent so subclasses that need both the
  # OpenAI client and account-level model overrides can have them. Every argument stays
  # optional, so existing `super()` callers keep the global default model.
  def initialize(feature: nil, account: nil, fallback_model: nil)
    usage_middleware = Llm::UsageTracker.openai_client_middleware(account: account, feature: usage_feature(feature)) if account
    @client = OpenAI::Client.new(
      access_token: account&.cosmos_api_key.presence || InstallationConfig.find_by!(name: 'COSMOS_OPEN_AI_API_KEY').value,
      uri_base: Llm::Config.endpoint(own_key: account&.cosmos_api_key.present?),
      log_errors: Rails.env.development?,
      &usage_middleware
    )
    super
  rescue StandardError => e
    raise "Failed to initialize OpenAI client: #{e.message}"
  end

  private

  def setup_model
    # When a feature is configured, defer to the parent's routing so account-level
    # overrides and per-feature defaults apply. Without one there is nothing to route
    # on, so keep the legacy global installation model.
    return super if @llm_feature.present?

    config_value = InstallationConfig.find_by(name: 'COSMOS_OPEN_AI_MODEL')&.value
    @model = (config_value.presence || DEFAULT_MODEL)
  end
end
