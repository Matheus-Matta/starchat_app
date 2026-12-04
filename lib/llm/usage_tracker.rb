# Records every LLM API response against the account that triggered it, whichever key
# paid the provider, so AI usage can be metered and billed per account.
module Llm::UsageTracker
  class << self
    # Runs after the provider has answered, so a metering failure is reported instead of
    # discarding a response that was already paid for.
    def record(account:, feature:, model:, input_tokens:, output_tokens: 0, cached_tokens: 0, source: nil)
      account.llm_usage_records.create!(
        feature: feature.to_s,
        model: model.to_s,
        credential_source: (source || source_for(account)).to_s,
        input_tokens: input_tokens.to_i,
        output_tokens: output_tokens.to_i,
        cached_tokens: cached_tokens.to_i
      )
    rescue StandardError => e
      StarchatsExceptionTracker.new(e, account: account).capture_exception
    end

    # Fires once per provider response, tool-call rounds included.
    def track_chat(chat, account:, feature:, source: nil)
      chat.after_message do |message|
        next unless message.role == :assistant

        record(account: account, feature: feature, model: message.model, input_tokens: message.tokens.input,
               output_tokens: message.tokens.output, cached_tokens: message.tokens.cache_read, source: source)
      end
    end

    # Faraday block for OpenAI::Client.new. Inserted first so it reads the request params
    # before multipart encoding and the response after JSON parsing.
    def openai_client_middleware(account:, feature:)
      ->(connection) { connection.builder.insert(0, OpenAiMiddleware, account: account, feature: feature) }
    end

    def source_for(account)
      account.cosmos_api_key.present? ? 'account' : 'system'
    end
  end

  class OpenAiMiddleware < Faraday::Middleware
    def initialize(app, account:, feature:)
      super(app)
      @account = account
      @feature = feature
    end

    def call(env)
      requested_model = request_model(env.request_body)

      @app.call(env).on_complete do |response_env|
        body = response_env.body
        usage = body['usage'] if body.is_a?(Hash)
        next if usage.blank?

        Llm::UsageTracker.record(
          account: @account, feature: @feature, model: body['model'] || requested_model,
          input_tokens: usage['prompt_tokens'] || usage['input_tokens'],
          output_tokens: usage['completion_tokens'] || usage['output_tokens'],
          cached_tokens: usage.dig('prompt_tokens_details', 'cached_tokens')
        )
      end
    end

    private

    def request_model(body)
      return body[:model] || body['model'] if body.is_a?(Hash)

      JSON.parse(body)['model'] if body.is_a?(String)
    rescue JSON::ParserError
      nil
    end
  end
end
