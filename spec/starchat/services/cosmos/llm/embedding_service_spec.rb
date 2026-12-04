require 'rails_helper'

RSpec.describe Cosmos::Llm::EmbeddingService, type: :service do
  def configure_embedding_model(value)
    InstallationConfig.find_or_initialize_by(name: 'COSMOS_EMBEDDING_MODEL').tap do |config|
      config.value = value
      config.locked = false
      config.save!
    end
  end

  describe '.embedding_model' do
    it 'uses the installation embedding model when configured' do
      configure_embedding_model('custom-embedding-model')

      expect(described_class.embedding_model).to eq('custom-embedding-model')
    end

    it 'falls back to the default embedding model when the installation value is blank' do
      configure_embedding_model('')

      expect(described_class.embedding_model).to eq(LlmConstants::DEFAULT_EMBEDDING_MODEL)
    end
  end

  describe '#get_embedding' do
    let(:account) { create(:account) }
    let(:embedding_response) { double('embedding_response', vectors: [0.1, 0.2], tokens: RubyLLM::Tokens.new(input: 2)) } # rubocop:disable RSpec/VerifiedDoubles

    it 'sends the installation embedding model to RubyLLM' do
      configure_embedding_model('custom-embedding-model')

      expect(RubyLLM).to receive(:embed).with('search text', hash_including(model: 'custom-embedding-model')).and_return(embedding_response)

      expect(described_class.new(account: account).get_embedding('search text')).to eq([0.1, 0.2])
    end
  end
end
