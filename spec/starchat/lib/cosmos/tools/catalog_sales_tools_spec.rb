require 'rails_helper'

RSpec.describe 'Cosmos catalog sales tools' do
  let(:account) { create(:account) }
  let(:assistant) { create(:cosmos_assistant, account: account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:tool_context) { Struct.new(:state).new({ conversation: { id: conversation.id } }) }
  let(:category) { account.catalog_categories.create!(name: 'Furniture') }
  let(:sofa) do
    account.catalog_products.create!(name: 'Sofa', category: category, variants_attributes: [
                                       { sku: 'SOFA-G', name: 'Gray', options: { 'Color' => 'Gray' }, price: 2000, stock_quantity: 2 },
                                       { sku: 'SOFA-B', name: 'Blue', options: { 'Color' => 'Blue' }, price: 2000, stock_quantity: 0 }
                                     ], product_type: 'variable')
  end
  let(:assembly) { account.catalog_products.create!(name: 'Assembly', product_type: 'service', variants_attributes: [{ sku: 'MONT', price: 150 }]) }
  let(:gray) { sofa.variants.find_by(sku: 'SOFA-G') }

  before { account.catalog_rules.create!(kind: 'service', suggested_product: assembly, categories: [category], price: 120) }

  it 'searches products and reports variant stock' do
    embedding_service = instance_double(Cosmos::Llm::EmbeddingService, get_embedding: Array.new(1536, 0.1))
    allow(Cosmos::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
    sofa

    result = JSON.parse(Cosmos::Tools::SearchProductsTool.new(assistant).perform(tool_context, query: 'sofa'))

    expect(result.first['variants'].to_h { |variant| [variant['sku'], variant['in_stock']] }).to eq('SOFA-G' => true, 'SOFA-B' => false)
  end

  it 'describes a product with what to offer with it' do
    result = JSON.parse(Cosmos::Tools::GetProductTool.new(assistant).perform(tool_context, product_id: sofa.id))

    expect(result['offer_with_it'])
      .to eq([{ 'kind' => 'service', 'variant_id' => assembly.default_variant.id, 'name' => 'Assembly', 'price' => '120.0' }])
  end

  it 'builds the cart, offering and pricing services by their rule' do
    added = JSON.parse(Cosmos::Tools::AddToCartTool.new(assistant).perform(tool_context, variant_id: gray.id))
    expect(added['offer_next'].sole).to include('name' => 'Assembly', 'for_variant_id' => gray.id)

    add_service = Cosmos::Tools::AddToCartTool.new(assistant).perform(tool_context, variant_id: assembly.default_variant.id, for_variant_id: gray.id)
    with_service = JSON.parse(add_service)
    expect(with_service['total']).to eq('2120.0')
    expect(with_service['offer_next']).to be_empty

    service_item = with_service['items'].find { |item| item['kind'] == 'service' }
    after_removal = JSON.parse(Cosmos::Tools::RemoveFromCartTool.new(assistant).perform(tool_context, item_id: service_item['item_id']))
    expect(after_removal['items'].pluck('name')).to eq(['Sofa - Gray'])

    expect(JSON.parse(Cosmos::Tools::ViewCartTool.new(assistant).perform(tool_context))['total']).to eq('2000.0')
    expect(Catalog::Cart.open_for(conversation).items.first.added_by).to eq('ai')
  end

  it 'sends products to the customer as the assistant' do
    result = Cosmos::Tools::SendProductsTool.new(assistant).perform(tool_context, variant_ids: "#{gray.id}, 0", message: 'Our sofas')

    expect(result).to eq('Sent 1 products to the customer')
    message = conversation.messages.outgoing.last
    expect([message.sender, message.content]).to eq([assistant, "Our sofas\n• Sofa - Gray — R$ 2.000,00"])
  end

  it 'answers when there is no conversation' do
    expect(Cosmos::Tools::ViewCartTool.new(assistant).perform(Struct.new(:state).new({}))).to eq('Conversation not found')
  end
end
