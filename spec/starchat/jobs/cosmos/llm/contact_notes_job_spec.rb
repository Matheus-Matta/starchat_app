require 'rails_helper'

RSpec.describe Cosmos::Llm::ContactNotesJob, type: :job do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:assistant) { create(:cosmos_assistant, account: account, config: { feature_memory: true }) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:notes_service) { instance_double(Cosmos::Llm::ContactNotesService, generate_and_update_notes: nil) }

  before do
    create(:cosmos_inbox, cosmos_assistant: assistant, inbox: inbox)
    allow(Cosmos::Llm::ContactNotesService).to receive(:new).with(assistant, conversation).and_return(notes_service)
  end

  it 'writes the contact notes' do
    described_class.perform_now(conversation, assistant)

    expect(notes_service).to have_received(:generate_and_update_notes)
  end

  it 'skips an assistant whose memory was turned off after the conversation was resolved' do
    assistant.update!(config: { feature_memory: false })

    described_class.perform_now(conversation, assistant)

    expect(notes_service).not_to have_received(:generate_and_update_notes)
  end
end
