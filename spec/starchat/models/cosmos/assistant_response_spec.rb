require 'rails_helper'

RSpec.describe Cosmos::AssistantResponse, type: :model do
  describe 'account validation' do
    it 'uses the assistant account when the account is not set' do
      assistant = create(:cosmos_assistant)
      assistant_response = build(:cosmos_assistant_response, assistant: assistant, account: nil)

      expect(assistant_response).to be_valid
      expect(assistant_response.account).to eq(assistant.account)
    end

    it 'rejects an assistant from another account' do
      account = create(:account)
      assistant_response = build(:cosmos_assistant_response, account: account)

      expect(assistant_response).not_to be_valid
      expect(assistant_response.errors[:assistant]).to include('is invalid')
    end
  end

  describe '.search' do
    let(:assistant) { create(:cosmos_assistant) }
    let(:embedding_service) { instance_double(Cosmos::Llm::EmbeddingService) }

    def unit_vector(axis)
      Array.new(1536, 0.0).tap { |vector| vector[axis] = 1.0 }
    end

    before do
      allow(Cosmos::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
      allow(embedding_service).to receive(:get_embedding).and_return(unit_vector(0))
    end

    it 'returns only the FAQs close enough to the query' do
      related = create(:cosmos_assistant_response, assistant: assistant, embedding: unit_vector(0))
      create(:cosmos_assistant_response, assistant: assistant, embedding: unit_vector(1))

      expect(assistant.responses.search('reset password', account: assistant.account)).to eq([related])
    end

    it 'returns at most five FAQs, nearest first' do
      responses = Array.new(6) do |index|
        create(:cosmos_assistant_response, assistant: assistant, embedding: unit_vector(0).tap { |vector| vector[1] = index * 0.1 })
      end

      expect(assistant.responses.search('reset password', account: assistant.account)).to eq(responses.first(5))
    end

    it 'returns nothing when the query has no embedding' do
      create(:cosmos_assistant_response, assistant: assistant, embedding: unit_vector(0))
      allow(embedding_service).to receive(:get_embedding).and_return([])

      expect(assistant.responses.search('', account: assistant.account)).to be_empty
    end
  end
end
