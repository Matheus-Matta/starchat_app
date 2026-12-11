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

  it 'sends each photo of a product in its own message, the variant photo first, as copies of the catalog files' do
    gray.image.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'gray.png', content_type: 'image/png')
    2.times do |index|
      sofa.images.attach(io: Rails.root.join('spec/assets/sample.png').open, filename: "sofa-#{index}.png", content_type: 'image/png')
    end

    result = Cosmos::Tools::SendProductPhotosTool.new(assistant).perform(tool_context, variant_id: gray.id)

    messages = conversation.messages.order(:id).last(3)
    attachments = messages.map { |message| message.attachments.sole }
    expect(result).to start_with('Sent 3 photos')
    expect(attachments.map { |attachment| attachment.file.filename.to_s }).to eq(%w[gray.png sofa-0.png sofa-1.png])
    expect(attachments.map { |attachment| attachment.file.blob_id }).not_to include(gray.image.blob_id)
    expect(Cosmos::Tools::SendProductPhotosTool.new(assistant).perform(tool_context, variant_id: assembly.default_variant.id))
      .to start_with('This product has no photos')
  end

  it 'closes the photos with the product card and its Add button on WhatsApp Cloud' do
    whatsapp_inbox = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).inbox
    conversation.update!(inbox: whatsapp_inbox)
    gray.image.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'gray.png', content_type: 'image/png')
    2.times do |index|
      sofa.images.attach(io: Rails.root.join('spec/assets/sample.png').open, filename: "sofa-#{index}.png", content_type: 'image/png')
    end

    result = Cosmos::Tools::SendProductPhotosTool.new(assistant).perform(tool_context, variant_id: gray.id)

    photos, card = conversation.messages.order(:id).last(3).partition { |message| message.attachments.any? }
    expect(result).to start_with('Sent 3 photos')
    expect(photos.map { |message| message.attachments.sole.file.filename.to_s }).to eq(%w[sofa-0.png sofa-1.png])
    expect(card.sole.content_attributes['catalog_add']).to include('variant_id' => gray.id)
    expect(tool_context.state[:sent_variant_ids]).to eq([gray.id])
  end

  it 'searches products and reports variant stock' do
    embedding_service = instance_double(Cosmos::Llm::EmbeddingService, get_embedding: Array.new(1536, 0.1))
    allow(Cosmos::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
    sofa

    result = JSON.parse(Cosmos::Tools::SearchProductsTool.new(assistant).perform(tool_context, query: 'sofa'))

    expect(result.first['variants'].to_h { |variant| [variant['sku'], variant['in_stock']] }).to eq('SOFA-G' => true, 'SOFA-B' => false)
  end

  it 'puts the variant named by the code the customer sent first, flagged' do
    sofa.update!(reference: 'SF-100')

    by_sku = JSON.parse(Cosmos::Tools::SearchProductsTool.new(assistant).perform(tool_context, query: 'cód. sofa b'))
    by_reference = JSON.parse(Cosmos::Tools::SearchProductsTool.new(assistant).perform(tool_context, query: 'ref sf100'))

    expect(by_sku.first['variants'].map { |variant| variant.slice('sku', 'matches_code') })
      .to eq([{ 'sku' => 'SOFA-B', 'matches_code' => true }, { 'sku' => 'SOFA-G' }])
    expect(by_reference.first['matches_code']).to be(true)
    expect(by_reference.first['variants'].pluck('matches_code').compact).to be_empty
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

  it 'sets the same total quantity on repeated tool calls and reports the restarted checkout' do
    service = Catalog::CartService.new(conversation: conversation, added_by: 'agent')
    service.add_item(variant: gray)
    service.cart.update!(checkout_step: 'payment')
    tool = Cosmos::Tools::AddToCartTool.new(assistant)

    first_reply = JSON.parse(tool.perform(tool_context, variant_id: gray.id, quantity: 2))
    second_reply = JSON.parse(tool.perform(tool_context, variant_id: gray.id, quantity: 2))

    expect(first_reply['checkout_step']).to eq('shopping')
    expect(second_reply['items'].sole['quantity']).to eq('2.0')
    expect(service.cart.items.reload.sole.quantity).to eq(2)
  end

  it 'sends products to the customer as the assistant, leaving out what is not for sale or out of stock' do
    blue = sofa.variants.find_by(sku: 'SOFA-B')
    result = Cosmos::Tools::SendProductsTool.new(assistant).perform(tool_context, variant_ids: "#{gray.id}, #{blue.id}, 0", message: 'Our sofas')

    expect(result).to eq("Sent 1 products to the customer. Not sent because they are not for sale or out of stock: #{blue.id}, 0")
    message = conversation.messages.outgoing.last
    expect([message.sender, message.content]).to eq([assistant, "Our sofas\n• Sofa - Gray — R$ 2.000,00"])
  end

  it 'refuses to send more products than a customer can compare' do
    ids = (1..(Cosmos::Tools::SendProductsTool::MAX_PRODUCTS + 1)).to_a.join(',')

    expect(Cosmos::Tools::SendProductsTool.new(assistant).perform(tool_context, variant_ids: ids))
      .to eq("Send between 1 and #{Cosmos::Tools::SendProductsTool::MAX_PRODUCTS} products at a time")
    expect(conversation.messages.outgoing).to be_empty
  end

  it 'answers the reason when the cart refuses a change instead of failing the reply' do
    add_to_cart = Cosmos::Tools::AddToCartTool.new(assistant)

    expect(add_to_cart.execute(tool_context, variant_id: gray.id, quantity: 3)).to eq('Not done: Only 2 units of Sofa - Gray are in stock')
    expect(add_to_cart.execute(tool_context, variant_id: gray.id, quantity: 1.5))
      .to eq('Not done: Sofa - Gray is sold by the unit, so the quantity must be a whole number')
    expect(add_to_cart.execute(tool_context, variant_id: assembly.default_variant.id, for_variant_id: gray.id))
      .to eq("Variant #{gray.id} is not a product in the cart; add the product first")
    expect(Catalog::Cart.open_for(conversation).items).to be_empty
  end

  it 'reports a kit as out of stock when a component is' do
    kit = account.catalog_products.create!(name: 'Sofa kit', product_type: 'kit', variants_attributes: [{ sku: 'KIT', price: 2500 }],
                                           kit_components_attributes: [{ variant_id: sofa.variants.find_by(sku: 'SOFA-B').id, quantity: 1 }])

    result = JSON.parse(Cosmos::Tools::GetProductTool.new(assistant).perform(tool_context, product_id: kit.id))

    expect(result['variants'].sole).to include('in_stock' => false, 'price' => '2500.0')
  end

  it 'answers when there is no conversation' do
    expect(Cosmos::Tools::ViewCartTool.new(assistant).perform(Struct.new(:state).new({}))).to eq('Conversation not found')
  end
end
