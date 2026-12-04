require 'ruby_llm'

module Llm::Config
  DEFAULT_MODEL = 'gpt-4.1-mini'.freeze
  OPENAI_ENDPOINT = 'https://api.openai.com/'.freeze

  class << self
    def initialized?
      @initialized ||= false
    end

    def initialize!
      return if @initialized

      configure_ruby_llm
      @initialized = true
    end

    def reset!
      @initialized = false
    end

    def with_api_key(api_key, api_base: nil)
      initialize!
      context = RubyLLM.context do |config|
        config.openai_api_key = api_key
        config.openai_api_base = api_base
      end

      yield context
    end

    # An account's own key takes precedence over the installation key.
    def api_key_for(account)
      account&.cosmos_api_key.presence || system_api_key
    end

    def context_for(account)
      own_key = account&.cosmos_api_key.present?
      with_api_key(api_key_for(account), api_base: api_base(own_key: own_key)) { |context| context }
    end

    # The custom installation endpoint only serves the installation key: a key the account
    # brought itself always goes to OpenAI. Endpoints are configured without the /v1 suffix.
    def endpoint(own_key:)
      return OPENAI_ENDPOINT if own_key

      openai_endpoint.presence || OPENAI_ENDPOINT
    end

    def api_base(own_key:)
      "#{endpoint(own_key: own_key).chomp('/')}/v1"
    end

    private

    def configure_ruby_llm
      RubyLLM.configure do |config|
        config.openai_api_key = system_api_key if system_api_key.present?
        config.openai_api_base = api_base(own_key: false)
        config.model_registry_file = Rails.root.join('config/llm_models.json').to_s
        config.openai_protocol = :chat_completions
        config.logger = Rails.logger
      end
    end

    def system_api_key
      InstallationConfig.find_by(name: 'COSMOS_OPEN_AI_API_KEY')&.value
    end

    def openai_endpoint
      InstallationConfig.find_by(name: 'COSMOS_OPEN_AI_ENDPOINT')&.value
    end
  end
end
