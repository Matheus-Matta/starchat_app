require 'rails_helper'

RSpec.describe Cosmos::ConversationCompletionService do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:service) { described_class.new(account: account, conversation_display_id: conversation.display_id) }
  let(:api_response) { { message: { 'complete' => true, 'reason' => 'Answered' } } }

  before { allow(service).to receive(:make_api_call).and_return(api_response) }

  def evaluated_transcript
    messages = nil
    expect(service).to have_received(:make_api_call) { |args| messages = args[:messages] }
    messages.last[:content]
  end

  it 'reads the decision from the model' do
    create(:message, conversation: conversation, account: account, message_type: :incoming, content: 'Thanks, that solved it')

    expect(service.perform).to eq(complete: true, reason: 'Answered')
  end

  it 'evaluates the end of a latest message longer than the limit instead of nothing' do
    long_content = "#{'a' * described_class::TRANSCRIPT_CHARACTER_LIMIT}the end"
    create(:message, conversation: conversation, account: account, message_type: :incoming, content: long_content)

    service.perform

    expect(evaluated_transcript).to include('the end')
  end

  it 'reports a failed call as an error so the conversation is evaluated again' do
    create(:message, conversation: conversation, account: account, message_type: :incoming, content: 'Hello')
    allow(service).to receive(:make_api_call).and_return({ error: 'timeout' })

    expect(service.perform).to eq(error: 'timeout')
  end

  [nil, 'incomplete', {}, { 'complete' => 'false' }].each do |message|
    context "when the model returns #{message.inspect}" do
      let(:api_response) { { message: message } }

      it 'reports an error instead of requesting a handoff' do
        create(:message, conversation: conversation, account: account, message_type: :incoming, content: 'Hello')

        expect(service.perform).to eq(error: 'Invalid conversation completion response')
      end
    end
  end

  it 'treats a conversation without messages as incomplete without calling the model' do
    expect(service.perform).to eq(complete: false, reason: 'No messages found')
    expect(service).not_to have_received(:make_api_call)
  end
end
