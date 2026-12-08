require 'rails_helper'

RSpec.describe 'Catalog orders API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account, name: 'Ana Souza') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:sofa) { account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 2000, stock_quantity: 5 }]) }
  let(:base_url) { "/api/v1/accounts/#{account.id}/catalog/orders" }

  before do
    account.enable_features!('catalog')
    cart_service = Catalog::CartService.new(conversation: conversation, added_by: 'agent')
    cart_service.add_item(variant: sofa.default_variant)
    cart_service.cart.update!(customer_document: '52998224725')
  end

  def create_order(user)
    post "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/catalog_cart/create_order",
         headers: user.create_new_auth_token, as: :json
    response.parsed_body
  end

  it 'creates an order from the cart and moves it through its steps' do
    order = create_order(admin)
    expect(order).to include('number' => 1, 'overall_status' => 'open', 'total' => '2000.0', 'customer_name' => 'Ana Souza')

    post "#{base_url}/#{order['id']}/confirm", headers: admin.create_new_auth_token, as: :json
    receipt = Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/avatar.png'), 'image/png')
    post "#{base_url}/#{order['id']}/payments", params: { payment_method: 'pix', amount: '2000', receipt: receipt },
                                                headers: admin.create_new_auth_token
    expect(response.parsed_body['payments'].first).to include('payment_method' => 'pix', 'amount' => '2000.0', 'receipt_name' => 'avatar.png')
    post "#{base_url}/#{order['id']}/fulfillment", params: { step: 'ready' }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('overall_status' => 'ready', 'payment_status' => 'paid')
    expect(sofa.default_variant.reload.stock_quantity).to eq(4)

    post "#{base_url}/#{order['id']}/fulfillment", params: { step: 'delivered' }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to eq('This step does not apply to the order now')
  end

  it 'hides an existing payment link once a partial payment changes its amount' do
    order_id = create_order(admin).fetch('id')
    order = account.catalog_orders.find(order_id)
    link = { 'amount' => '2000.00', 'url' => 'https://mp.test/pay' }
    order.update!(checkout: link)

    get "#{base_url}/#{order.id}", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['checkout']).to eq(link)

    post "#{base_url}/#{order.id}/payments", params: { payment_method: 'cash', amount: '500' }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('checkout' => nil, 'balance_due' => '1500.0')
    expect(order.reload.checkout).to eq(link)
  end

  it 'lists orders by status and finds them by number, CPF or name' do
    create_order(admin)

    get base_url, params: { q: 'ana' }, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('number')).to eq([1])
    expect(response.parsed_body['meta']).to include('total_count' => 1, 'status_counts' => { 'open' => 1 })

    get base_url, params: { status: 'completed' }, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload']).to be_empty
  end

  it 'shows agents only the orders of conversations they can open' do
    order = create_order(admin)

    get "#{base_url}/#{order['id']}", headers: agent.create_new_auth_token
    expect(response).to have_http_status(:not_found)

    create(:inbox_member, inbox: inbox, user: agent)
    post "#{base_url}/#{order['id']}/cancel", params: { reason: 'Duplicated' }, headers: agent.create_new_auth_token, as: :json
    expect(response.parsed_body).to include('overall_status' => 'cancelled', 'cancel_reason' => 'Duplicated')
  end
end
