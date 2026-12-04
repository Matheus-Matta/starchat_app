class Cosmos::Llm::EmbeddingService < Llm::BaseOpenAiService
  class EmbeddingsError < StandardError; end

  # Embeddings go through RubyLLM, so the parent's OpenAI client (and the installation key it requires) is skipped.
  def initialize(account:) # rubocop:disable Lint/MissingSuper
    @account = account
    @embedding_model = self.class.embedding_model
  end

  def self.embedding_model
    InstallationConfig.find_by(name: 'COSMOS_EMBEDDING_MODEL')&.value.presence || LlmConstants::DEFAULT_EMBEDDING_MODEL
  end

  def get_embedding(content, model: @embedding_model)
    return [] if content.blank?

    instrument_embedding_call(instrumentation_params(content, model)) do
      embedding = RubyLLM.embed(content, model: model, context: Llm::Config.context_for(@account))
      Llm::UsageTracker.record(account: @account, feature: 'embedding', model: model, input_tokens: embedding.tokens.input)
      embedding.vectors
    end
  rescue RubyLLM::Error => e
    Rails.logger.error "Embedding API Error: #{e.message}"
    raise EmbeddingsError, "Failed to create an embedding: #{e.message}"
  end

  private

  def instrumentation_params(content, model)
    {
      span_name: 'llm.cosmos.embedding',
      model: model,
      input: content,
      feature_name: 'embedding',
      account_id: @account.id
    }
  end
end
