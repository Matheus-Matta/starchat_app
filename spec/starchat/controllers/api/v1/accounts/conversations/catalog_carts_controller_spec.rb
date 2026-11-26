require 'rails_helper'

RSpec.describe 'Conversation catalog cart API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:cart_url) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/catalog_cart" }
  let(:category) { account.catalog_categories.create!(name: 'Furniture') }
  let(:sofa) { account.catalog_products.create!(name: 'Sofa', category: category, variants_attributes: [{ sku: 'SOFA', price: 2000 }]) }
  let(:assembly) { account.catalog_products.create!(name: 'Assembly', product_type: 'service', variants_attributes: [{ sku: 'MONT', price: 150 }]) }

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    account.enable_features!('catalog')
    account.catalog_rules.create!(kind: 'service', suggested_product: assembly, categories: [category], price: 120)
  end

  it 'returns no cart before anything is added' do
    get cart_url, headers: agent.create_new_auth_token

    expect(response.parsed_body).to be_nil
  end

  it 'does not create a cart when closing a conversation cart that is already absent' do
    expect { post "#{cart_url}/close", headers: agent.create_new_auth_token }.not_to change(Catalog::Cart, :count)

    expect(response.parsed_body).to be_nil
  end

  it 'does not create a cart when removing an item from an already closed cart' do
    service = Catalog::CartService.new(conversation: conversation, added_by: 'agent')
    item = service.add_item(variant: sofa.default_variant)
    service.cart.update!(status: 'closed')

    expect { delete "#{cart_url}/items/#{item.id}", headers: agent.create_new_auth_token }.not_to change(Catalog::Cart, :count)

    expect(response).to have_http_status(:not_found)
    expect(item.reload.quantity).to eq(1)
  end

  it 'adds products, offers what goes with them and adds the offer under its product' do
    post "#{cart_url}/items", params: { variant_id: sofa.default_variant.id }, headers: agent.create_new_auth_token, as: :json
    cart = response.parsed_body
    expect(cart['suggestions'].map { |suggestion| [suggestion['name'], suggestion['price']] }).to eq([['Assembly', '120.0']])

    post "#{cart_url}/items", headers: agent.create_new_auth_token, as: :json,
                              params: { variant_id: assembly.default_variant.id, parent_item_id: cart['items'].first['id'] }
    cart = response.parsed_body
    expect(cart['items'].map { |item| [item['name'], item['kind'], item['unit_price']] })
      .to eq([%w[Sofa product 2000.0], %w[Assembly service 120.0]])
    expect(cart['total']).to eq('2120.0')
    expect(cart['suggestions']).to be_empty
  end

  it 'changes quantities, removes items and closes the cart' do
    post "#{cart_url}/items", params: { variant_id: sofa.default_variant.id }, headers: agent.create_new_auth_token, as: :json
    item_id = response.parsed_body['items'].first['id']

    patch "#{cart_url}/items/#{item_id}", params: { quantity: 3 }, headers: agent.create_new_auth_token, as: :json
    expect(response.parsed_body['total']).to eq('6000.0')

    delete "#{cart_url}/items/#{item_id}", headers: agent.create_new_auth_token
    expect(response.parsed_body['items']).to be_empty

    post "#{cart_url}/close", headers: agent.create_new_auth_token
    expect(response.parsed_body).to be_nil
  end

  it 'sends the cart summary and products to the customer' do
    post "#{cart_url}/items", params: { variant_id: sofa.default_variant.id }, headers: agent.create_new_auth_token, as: :json

    post "#{cart_url}/send_summary", headers: agent.create_new_auth_token
    expect(conversation.messages.outgoing.last.content).to include('1x Sofa', 'Total: R$ 2.000,00')

    post "#{cart_url}/send_products", params: { variant_ids: [sofa.default_variant.id] }, headers: agent.create_new_auth_token, as: :json
    expect(conversation.messages.outgoing.last.content).to include('Sofa — R$ 2.000,00')
  end

  it 'refuses a quantity the product cannot be sold in and says why' do
    post "#{cart_url}/items", params: { variant_id: sofa.default_variant.id, quantity: 1.5 }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to eq('Sofa is sold by the unit, so the quantity must be a whole number')
  end

  it 'is not available to agents outside the conversation inbox' do
    outsider = create(:user, account: account, role: :agent)

    get cart_url, headers: outsider.create_new_auth_token

    expect(response).to have_http_status(:unauthorized)
  end
end
