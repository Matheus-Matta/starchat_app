require 'rails_helper'

RSpec.describe 'Catalog sales report API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Bia') }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:furniture) { account.catalog_categories.create!(name: 'Furniture') }
  let(:living_room) { account.catalog_categories.create!(name: 'Living room', parent: furniture) }
  let(:sofa) do
    account.catalog_products.create!(name: 'Sofa', category: living_room, variants_attributes: [{ sku: 'SOFA', price: 2000, stock_quantity: 9 }])
  end
  let(:lamp) { account.catalog_products.create!(name: 'Lamp', variants_attributes: [{ sku: 'LAMP', price: 100, stock_quantity: 9 }]) }
  let(:url) { "/api/v1/accounts/#{account.id}/catalog/sales_report" }
  let(:period) { { since: 1.day.ago.to_i, until: 1.minute.from_now.to_i, timezone: 'America/Sao_Paulo' } }

  before { account.enable_features!('catalog') }

  def sell(*variants, seller: admin)
    conversation = create(:conversation, account: account, inbox: inbox)
    cart_service = Catalog::CartService.new(conversation: conversation, added_by: 'agent')
    variants.each { |variant| cart_service.add_item(variant: variant) }
    Catalog::OrderCreationService.new(cart: cart_service.cart, source: 'agent', user: seller).perform
  end

  it 'sums the sales with the average ticket overall, by seller and by category, leaving cancelled orders apart' do
    sell(sofa.default_variant, lamp.default_variant)
    sell(lamp.default_variant)
    Catalog::OrderService.new(order: sell(sofa.default_variant), user: admin).cancel('gave up')

    get url, params: period, headers: admin.create_new_auth_token

    report = response.parsed_body
    expect(report['summary']).to include('orders' => 2, 'revenue' => '2200.0', 'average_ticket' => '1100.0', 'units' => '3.0')
    expect(report['cancelled']).to eq('orders' => 1, 'revenue' => '2000.0')
    expect(report['by_seller']).to eq([{ 'key' => admin.id.to_s, 'name' => 'Bia', 'orders' => 2, 'revenue' => '2200.0',
                                         'average_ticket' => '1100.0', 'share' => '100.0' }])
    expect(report['by_category'].map { |row| row.slice('name', 'orders', 'revenue', 'average_ticket') })
      .to eq([{ 'name' => 'Furniture > Living room', 'orders' => 1, 'revenue' => '2000.0', 'average_ticket' => '2000.0' },
              { 'name' => nil, 'orders' => 2, 'revenue' => '200.0', 'average_ticket' => '100.0' }])
  end

  it 'filters by category, subcategories included, and by seller' do
    sell(sofa.default_variant)
    sell(lamp.default_variant, seller: agent)

    get url, params: period.merge(category_id: furniture.id), headers: admin.create_new_auth_token
    expect(response.parsed_body['summary']).to include('orders' => 1, 'revenue' => '2000.0')

    get url, params: period.merge(seller_id: agent.id), headers: admin.create_new_auth_token
    expect(response.parsed_body['summary']).to include('orders' => 1, 'revenue' => '100.0')
  end

  it 'returns a whole breakdown, past the top limit, and refuses unknown ones' do
    stub_const('Catalog::SalesReportService::TOP_LIMIT', 1)
    sell(sofa.default_variant)
    sell(lamp.default_variant)

    get "#{url}/breakdown", params: period.merge(name: 'top_products'), headers: admin.create_new_auth_token
    expect(response.parsed_body['rows'].pluck('sku')).to eq(%w[SOFA LAMP])

    get "#{url}/breakdown", params: period.merge(name: 'orders'), headers: admin.create_new_auth_token
    expect(response).to have_http_status(:bad_request)
  end

  it 'exports the orders of the period as CSV' do
    sell(lamp.default_variant)

    get "#{url}/export", params: period, headers: admin.create_new_auth_token

    expect(response.body.lines.second).to start_with('1,').and include('Open', 'Agent', 'Bia', '100.0')
  end

  it 'is only for administrators' do
    get url, params: period, headers: agent.create_new_auth_token

    expect(response).to have_http_status(:unauthorized)
  end
end
