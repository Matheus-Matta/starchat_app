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

  ['', '/breakdown', '/export'].each do |path|
    it "rejects missing, invalid and reversed periods on #{path.presence || '/'}" do
      headers = admin.create_new_auth_token
      [
        { since: nil },
        { until: 'invalid' },
        { since: '123.45' },
        { since: [period[:since]] },
        { until: 10**20 },
        { since: period[:until] + 1 }
      ].each do |invalid|
        get "#{url}#{path}", params: period.merge(name: 'by_city').merge(invalid).compact, headers: headers

        expect(response).to have_http_status(:bad_request)
      end
    end
  end

  it 'includes the whole final second and uses the same period in the dashboard, breakdown and CSV' do
    first = sell(lamp.default_variant)
    last = sell(sofa.default_variant)
    outside = sell(lamp.default_variant)
    start_at = Time.utc(2026, 1, 1, 3)
    end_at = start_at + 1.day
    first.update_columns(created_at: start_at)
    last.update_columns(created_at: end_at - 0.001)
    outside.update_columns(created_at: end_at)
    params = period.merge(since: start_at.to_i, until: end_at.to_i - 1)
    headers = admin.create_new_auth_token

    get url, params: params, headers: headers
    expect(response.parsed_body['summary']).to include('orders' => 2, 'revenue' => '2100.0')
    expect(response.parsed_body['by_day'].pluck('date')).to eq(['2026-01-01'])

    get "#{url}/breakdown", params: params.merge(name: 'top_products'), headers: headers
    expect(response.parsed_body['rows'].pluck('sku')).to eq(%w[SOFA LAMP])

    get "#{url}/export", params: params, headers: headers
    expect(CSV.parse(response.body, headers: true).map { |row| row[0] }).to eq([first.number.to_s, last.number.to_s])
  end

  it 'limits and orders city rankings in the dashboard while keeping all cities in the breakdown' do
    stub_const('Catalog::SalesReportService::TOP_LIMIT', 1)
    sell(lamp.default_variant).update!(delivery_address: { city: 'Zurich' })
    sell(lamp.default_variant).update!(delivery_address: { city: 'Amsterdam' })
    sell(sofa.default_variant).update!(delivery_address: { city: 'Sao Paulo', state: 'SP' })
    headers = admin.create_new_auth_token

    get url, params: period, headers: headers
    expect(response.parsed_body['by_city']).to contain_exactly(include('key' => 'Sao Paulo/SP', 'share' => '90.9'))

    get "#{url}/breakdown", params: period.merge(name: 'by_city'), headers: headers
    expect(response.parsed_body['rows'].pluck('key')).to eq(['Sao Paulo/SP', 'Amsterdam', 'Zurich'])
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
