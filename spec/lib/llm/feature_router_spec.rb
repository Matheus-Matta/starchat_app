# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Llm::FeatureRouter do
  let(:account) { create(:account) }

  describe '.resolve' do
    before do
      allow(StarchatsApp).to receive(:self_hosted_enterprise?).and_return(false)
    end

    it 'returns the feature default without an account' do
      resolved = described_class.resolve(feature: 'editor')

      expect(resolved).to eq(
        feature: 'editor',
        provider: 'openai',
        model: 'gpt-6-luna',
        source: :default
      )
    end

    it 'uses a valid account model override' do
      account.update!(cosmos_models: { 'editor' => 'gpt-5.1' })

      resolved = described_class.resolve(feature: 'editor', account: account)

      expect(resolved).to include(
        feature: 'editor',
        provider: 'openai',
        model: 'gpt-5.1',
        source: :account_override
      )
    end

    it 'uses a valid account model override for an internal feature' do
      account.update!(cosmos_models: { 'conversation_completion' => 'gpt-5.2' })

      resolved = described_class.resolve(feature: 'conversation_completion', account: account)

      expect(resolved).to include(
        feature: 'conversation_completion',
        provider: 'openai',
        model: 'gpt-5.2',
        source: :account_override
      )
    end

    it 'uses the installation model for conversation completion on self-hosted Enterprise' do
      allow(StarchatsApp).to receive(:self_hosted_enterprise?).and_return(true)
      InstallationConfig.find_or_initialize_by(name: 'COSMOS_OPEN_AI_MODEL').update!(value: 'gpt-5.1')

      resolved = described_class.resolve(feature: 'conversation_completion', account: account)

      expect(resolved).to eq(
        feature: 'conversation_completion',
        provider: 'openai',
        model: 'gpt-5.1',
        source: :installation_override
      )
    end

    it 'keeps the OpenAI provider for a custom installation model' do
      allow(StarchatsApp).to receive(:self_hosted_enterprise?).and_return(true)
      InstallationConfig.find_or_initialize_by(name: 'COSMOS_OPEN_AI_MODEL').update!(value: 'custom-openai-model')

      resolved = described_class.resolve(feature: 'conversation_completion', account: account)

      expect(resolved).to include(
        provider: 'openai',
        model: 'custom-openai-model',
        source: :installation_override
      )
    end

    it 'keeps account overrides ahead of the installation model' do
      allow(StarchatsApp).to receive(:self_hosted_enterprise?).and_return(true)
      InstallationConfig.find_or_initialize_by(name: 'COSMOS_OPEN_AI_MODEL').update!(value: 'gpt-5.1')
      account.update!(cosmos_models: { 'conversation_completion' => 'gpt-5.2' })

      resolved = described_class.resolve(feature: 'conversation_completion', account: account)

      expect(resolved).to include(
        model: 'gpt-5.2',
        source: :account_override
      )
    end

    it 'resolves GPT-5.2 as the assistant default when Cosmos V2 is enabled without storing an account override' do
      account.enable_features!('cosmos_integration_v2')

      resolved = described_class.resolve(feature: 'assistant', account: account)

      expect(resolved).to include(
        feature: 'assistant',
        provider: 'openai',
        model: 'gpt-5.2',
        source: :default
      )
      expect(account.reload.cosmos_models).to be_nil
    end

    it 'keeps account model overrides ahead of the Cosmos V2 default' do
      account.enable_features!('cosmos_integration_v2')
      account.update!(cosmos_models: { 'assistant' => 'gpt-5.1' })

      resolved = described_class.resolve(feature: 'assistant', account: account)

      expect(resolved).to include(
        model: 'gpt-5.1',
        source: :account_override
      )
    end

    it 'falls back to the feature default when the account override is invalid' do
      account.cosmos_models = { 'editor' => 'invalid-model' }

      resolved = described_class.resolve(feature: 'editor', account: account)

      expect(resolved).to include(
        model: 'gpt-6-luna',
        source: :default
      )
    end

    it 'falls back to the feature default when the account override is blank' do
      account.update!(cosmos_models: { 'editor' => '' })

      resolved = described_class.resolve(feature: 'editor', account: account)

      expect(resolved).to include(
        model: 'gpt-6-luna',
        source: :default
      )
    end

    it 'uses the feature reasoning effort when the model supports it' do
      allow(Llm::Models).to receive(:features).and_return('copilot_workflows' => { 'reasoning_effort' => 'high' })

      expect(described_class.reasoning_effort(feature: 'copilot_workflows', model: 'gpt-5.2')).to eq(:high)
    end

    it 'does not force reasoning parameters onto custom endpoints' do
      InstallationConfig.find_or_initialize_by(name: 'COSMOS_OPEN_AI_ENDPOINT').update!(value: 'https://custom.example')

      expect(described_class.reasoning_effort(feature: 'copilot_workflows', model: 'gpt-5.2')).to be_nil
    end

    it 'raises for unknown features' do
      expect { described_class.resolve(feature: 'unknown_feature') }
        .to raise_error(described_class::UnknownFeatureError, 'Unknown LLM feature: unknown_feature')
    end
  end
end
