require 'rails_helper'

RSpec.describe Cosmos::ProductSuggestionService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:service) { described_class.new(account: account, conversation_display_id: conversation.display_id) }
  let(:mock_chat) { instance_double(RubyLLM::Chat) }
  let(:mock_context) { instance_double(RubyLLM::Context, chat: mock_chat) }
  let(:offer) { 'O Sofá Cinza sai por R$ 2.000,00. Quer que eu separe um?' }

  def llm_message(content)
    instance_double(RubyLLM::Message, content: content, parsed: content, tokens: RubyLLM::Tokens.new(input: 10, output: 5))
  end

  before do
    create(:installation_config, name: 'COSMOS_OPEN_AI_API_KEY', value: 'test-key')
    allow(Llm::Config).to receive(:with_api_key).and_yield(mock_context)
    allow(mock_chat).to receive_messages(after_message: mock_chat, with_instructions: mock_chat, with_schema: mock_chat, with_thinking: mock_chat)
    allow(account).to receive(:feature_enabled?).and_call_original
    allow(account).to receive(:feature_enabled?).with('cosmos_tasks').and_return(true)
    account.catalog_products.create!(name: 'Sofá Cinza', variants_attributes: [{ sku: 'SOFA', price: 2000, stock_quantity: 3 }])
    account.catalog_products.create!(name: 'Luminária', variants_attributes: [{ sku: 'LAMP', price: 100, stock_quantity: 3 }])
  end

  it 'searches the catalog with the terms of the conversation and offers among the products found' do
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, content: 'Oi, quero um sofá')
    asked = []
    allow(mock_chat).to receive(:ask) do |content|
      asked << content
      llm_message(asked.one? ? { 'terms' => ['sofá'] } : offer)
    end

    expect(service.perform[:message]).to eq(offer)
    expect(asked.last).to include('Sofá Cinza', '2000.0')
    expect(asked.last).not_to include('Luminária')
  end

  it 'says so when the customer has not written yet or no product fits' do
    expect(service.perform[:error]).to eq(I18n.t('cosmos.product_suggestion.no_customer_messages'))

    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, content: 'Quero um sofá')
    allow(mock_chat).to receive(:ask).and_return(llm_message({ 'terms' => ['sofá'] }), llm_message('NO_MATCH'))
    expect(described_class.new(account: account, conversation_display_id: conversation.display_id).perform[:error])
      .to eq(I18n.t('cosmos.product_suggestion.no_match'))
  end

  it 'skips the second model call when structured output contains no usable terms' do
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, content: 'Oi, quero um sofá')
    expect(mock_chat).to receive(:ask).once.and_return(llm_message({ 'terms' => [nil, 42, ' ', 'a' * 41] }))
    expect(Catalog::ProductSearchService).not_to receive(:new)

    expect(service.perform[:error]).to eq(I18n.t('cosmos.product_suggestion.no_match'))
  end

  it 'skips the second model call when the matching product is out of stock' do
    account.catalog_products.find_by!(name: 'Sofá Cinza').default_variant.update!(stock_quantity: 0)
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, content: 'Quero um sofá')
    expect(mock_chat).to receive(:ask).once.and_return(llm_message({ 'terms' => ['sofá'] }))

    expect(service.perform[:error]).to eq(I18n.t('cosmos.product_suggestion.no_match'))
  end

  it 'filters unavailable variants before applying the limit sent to the model' do
    product = account.catalog_products.find_by!(name: 'Sofá Cinza')
    product.update!(product_type: 'variable')
    product.default_variant.update!(stock_quantity: 0)
    10.times do |index|
      product.variants.create!(sku: "SOFA-DRY-#{index}", name: "Sold out #{index}", price: 1950, stock_quantity: 0, position: index + 1)
    end
    product.variants.create!(sku: 'SOFA-AVAILABLE', name: 'Grafite', price: 2000, stock_quantity: 3, position: 11)
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, content: 'Quero um sofá')
    allow(mock_chat).to receive(:ask).and_return(llm_message({ 'terms' => ['sofá'] }), llm_message(offer))

    expect(service.perform[:message]).to eq(offer)
    expect(mock_chat).to have_received(:ask).with(include('Grafite'))
    expect(mock_chat).not_to have_received(:ask).with(include('Sold out'))
  end

  it 'stops after a provider timeout and returns a safe error' do
    create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :incoming, content: 'Oi, quero um sofá')
    expect(mock_chat).to receive(:ask).once.and_raise(Faraday::TimeoutError, 'Private upstream details')
    expect(Catalog::ProductSearchService).not_to receive(:new)

    result = service.perform

    expect(result[:error]).to eq(I18n.t('cosmos.task_failed'))
    expect(result).not_to have_key(:follow_up_context)
  end
end
