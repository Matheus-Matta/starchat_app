require 'rails_helper'

RSpec.describe Cosmos::Supervision::MessageReviewService do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, name: 'Bruno') }
  let(:assistant) { create(:cosmos_assistant, account: account, supervision_rules: ['Never promise a delivery date']) }
  let(:conversation) { create(:conversation, account: account) }
  let(:message) do
    create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :outgoing,
                     sender: agent, content: 'It arrives tomorrow, guaranteed!')
  end
  let(:service) { described_class.new(messages: [message], assistant: assistant) }

  before do
    create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :incoming,
                     content: 'When does my order arrive?')
  end

  def stub_model(result)
    allow(service).to receive(:make_api_call).and_return(result)
  end

  it 'sends the rules and the conversation, with the message to review marked' do
    stub_model(message: { 'messages' => [] })

    service.perform

    expect(service).to have_received(:make_api_call) do |args|
      expect(args[:feature]).to eq('supervision')
      prompt = args[:messages].last[:content]
      expect(prompt).to include('- Never promise a delivery date', 'Customer: When does my order arrive?',
                                "[Agent message 1] Agent (Bruno): #{message.content}")
      expect(prompt.scan(message.content).size).to eq(1)
    end
  end

  it 'returns the broken rules and how the message could be written' do
    stub_model(message: { 'messages' => [{ 'number' => 1, 'better_reply' => 'Let me check the delivery estimate for you.',
                                           'violations' => [{ 'rule' => 'Never promise a delivery date', 'explanation' => 'Promised tomorrow' }] }] })

    expect(service.perform).to eq(message => { violations: [{ rule: 'Never promise a delivery date', explanation: 'Promised tomorrow' }],
                                               better_reply: 'Let me check the delivery estimate for you.' })
  end

  it 'returns no reviews when the messages follow the rules' do
    stub_model(message: { 'messages' => [] })

    expect(service.perform).to eq({})
  end

  it 'reviews the messages an agent sent in a row in one call, and gives each broken rule to its message' do
    greeting = create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :outgoing,
                                sender: agent, content: 'Hi! Let me check.')
    batch = described_class.new(messages: [greeting, message], assistant: assistant)
    allow(batch).to receive(:make_api_call).and_return(
      message: { 'messages' => [{ 'number' => 2, 'violations' => [{ 'rule' => 'Never promise a delivery date', 'explanation' => 'Tomorrow' }] },
                                { 'number' => 7, 'violations' => [{ 'rule' => 'Made up', 'explanation' => 'No such message' }] }] }
    )

    expect(batch.perform.keys).to eq([message])
    expect(batch).to have_received(:make_api_call).once do |args|
      expect(args[:messages].last[:content]).to include('[Agent message 1] Agent (Bruno): Hi! Let me check.',
                                                        "[Agent message 2] Agent (Bruno): #{message.content}")
    end
  end

  it 'leaves out how the message could be when that option is off' do
    assistant.update!(config: { supervision_better_reply: false })
    stub_model(message: { 'messages' => [{ 'number' => 1, 'better_reply' => 'Let me check.',
                                           'violations' => [{ 'rule' => 'Never promise a delivery date', 'explanation' => 'Promised' }] }] })

    expect(service.perform[message][:better_reply]).to be_nil
    expect(service).to have_received(:make_api_call) do |args|
      expect(args[:messages].first[:content]).to include('Leave better_reply empty.')
    end
  end

  context 'when the conversation has a sale' do
    let(:variant) { account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 100 }]).variants.first }

    before do
      account.enable_features!('catalog')
      cart = Catalog::Cart.create!(account: account, conversation: conversation, inbox: conversation.inbox, contact: conversation.contact,
                                   source: 'agent')
      cart.items.create!(variant: variant, name: 'Sofa', sku: variant.sku, quantity: 1, unit_price: 80, added_by: 'agent')
    end

    it 'checks the agent against the cart, with the catalog price beside a changed one' do
      stub_model(message: { 'messages' => [] })

      service.perform

      expect(service).to have_received(:make_api_call) do |args|
        expect(args[:messages].last[:content]).to include('# Sale in this conversation', '- 1 x Sofa at 80.0 (catalog price 100.0)',
                                                          'match the catalog and the order')
      end
    end
  end

  it 'returns nil when the review could not be made' do
    stub_model(error: 'timeout')

    expect(service.perform).to be_nil
  end
end
