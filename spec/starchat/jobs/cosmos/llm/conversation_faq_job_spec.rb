require 'rails_helper'

RSpec.describe Cosmos::Llm::ConversationFaqJob, type: :job do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:assistant) { create(:cosmos_assistant, account: account, config: { feature_faq: true }) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, first_reply_created_at: Time.zone.now) }
  let(:faq_service) { instance_double(Cosmos::Llm::ConversationFaqService, generate_suggestions: []) }
  let(:lock_manager) { instance_double(Redis::LockManager, lock: true, unlock: true) }
  let(:lock_key) { "COSMOS_CONVERSATION_FAQ_LOCK::#{assistant.id}::en" }

  before do
    account.enable_features!('cosmos_integration')
    create(:cosmos_inbox, inbox: inbox, cosmos_assistant: assistant)
    conversation.update!(status: :resolved)
    allow(Redis::LockManager).to receive(:new).and_return(lock_manager)
    allow(Cosmos::Llm::ConversationFaqService).to receive(:new).and_return(faq_service)
  end

  describe '#perform' do
    it 'uses the assistant captured when the job was enqueued' do
      replacement_assistant = create(:cosmos_assistant, account: account, config: { feature_faq: true })
      inbox.cosmos_inbox.update!(cosmos_assistant: replacement_assistant)

      expect(inbox.reload.cosmos_assistant).to eq(replacement_assistant)
      expect(Cosmos::Llm::ConversationFaqService).to receive(:new)
        .with(assistant, conversation)
        .and_return(faq_service)
      expect(faq_service).to receive(:generate_suggestions)

      described_class.perform_now(conversation, assistant)
    end

    it 'locks FAQ grouping using the normalized account locale despite the conversation language' do
      account.update!(locale: 'pt_BR')
      conversation.update!(additional_attributes: { conversation_language: 'fr' })
      expected_key = "COSMOS_CONVERSATION_FAQ_LOCK::#{assistant.id}::pt"

      expect(lock_manager).to receive(:lock).with(expected_key, described_class::LOCK_TIMEOUT).and_return(true)
      expect(lock_manager).to receive(:unlock).with(expected_key)

      described_class.perform_now(conversation, assistant)
    end

    context 'when another job holds the grouping lock' do
      before do
        allow(lock_manager).to receive(:lock).with(lock_key, described_class::LOCK_TIMEOUT).and_return(false)
      end

      it 'does not generate suggestions concurrently' do
        expect(Cosmos::Llm::ConversationFaqService).not_to receive(:new)

        expect do
          described_class.new.perform(conversation, assistant)
        end.to(raise_error do |error|
          expect(error.class.name).to eq('MutexApplicationJob::LockAcquisitionError')
        end)
      end
    end
  end
end
