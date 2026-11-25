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
  let(:service) { described_class.new(message: message, assistant: assistant) }

  before do
    create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :incoming,
                     content: 'When does my order arrive?')
  end

  def stub_model(result)
    allow(service).to receive(:make_api_call).and_return(result)
  end

  it 'sends the rules, the conversation and the message to review' do
    stub_model(message: { 'violations' => [], 'better_reply' => '' })

    service.perform

    expect(service).to have_received(:make_api_call) do |args|
      expect(args[:feature]).to eq('supervision')
      prompt = args[:messages].last[:content]
      expect(prompt).to include('- Never promise a delivery date', 'Customer: When does my order arrive?',
                                "# Agent message to review\n#{message.content}")
      expect(prompt.scan(message.content).size).to eq(1)
    end
  end

  it 'returns the broken rules and how the message could be written' do
    stub_model(message: { 'violations' => [{ 'rule' => 'Never promise a delivery date', 'explanation' => 'Promised tomorrow' }],
                          'better_reply' => 'Let me check the delivery estimate for you.' })

    expect(service.perform).to eq(violations: [{ rule: 'Never promise a delivery date', explanation: 'Promised tomorrow' }],
                                  better_reply: 'Let me check the delivery estimate for you.')
  end

  it 'returns no violations for a message that follows the rules' do
    stub_model(message: { 'violations' => [], 'better_reply' => '' })

    expect(service.perform).to eq(violations: [], better_reply: nil)
  end

  it 'leaves out how the message could be when that option is off' do
    assistant.update!(config: { supervision_better_reply: false })
    stub_model(message: { 'violations' => [{ 'rule' => 'Never promise a delivery date', 'explanation' => 'Promised' }],
                          'better_reply' => 'Let me check.' })

    expect(service.perform[:better_reply]).to be_nil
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
      stub_model(message: { 'violations' => [], 'better_reply' => '' })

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
