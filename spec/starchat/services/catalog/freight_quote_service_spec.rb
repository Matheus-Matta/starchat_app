require 'rails_helper'

RSpec.describe Catalog::FreightQuoteService do
  let(:account) { create(:account) }
  let(:json) { { status: 200, headers: { 'Content-Type' => 'application/json' } } }
  let(:route_url) { %r{router\.project-osrm\.org/route/v1/driving} }

  before do
    # The CEP and route caches are shared by every account: each example starts without them.
    [Catalog::ZipCoordinate, Catalog::ZipDistance].each(&:delete_all)
    account.catalog_freight_tables.create!(
      name: 'Carrier', kind: 'zip_range', lead_days: 5, zip_ranges_attributes: [
        { zip_start: '01000-000', zip_end: '19999-999', value: 59.9, label: 'São Paulo state' },
        { zip_start: '01000000', zip_end: '09999999', value: 39.9, lead_days: 2, label: 'Greater SP' }
      ]
    )
    account.catalog_freight_tables.create!(name: 'Own delivery', kind: 'distance', origin_zip: '01001-000', price_per_km: 2.5, fixed_fee: 10,
                                           min_value: 25, max_distance_km: 60, lead_days: 1)
    account.catalog_freight_tables.create!(name: 'Paused', kind: 'zip_range', active: false)
    stub_request(:get, 'https://cep.awesomeapi.com.br/json/01001000').to_return(json.merge(body: { lat: '-23.5503', lng: '-46.6339' }.to_json))
    stub_request(:get, 'https://cep.awesomeapi.com.br/json/04538133').to_return(json.merge(body: { lat: '-23.5869', lng: '-46.6826' }.to_json))
  end

  it 'quotes every active table, cheapest first, with the narrowest range and the road km' do
    stub_request(:get, route_url).to_return(json.merge(body: { routes: [{ distance: 8200 }] }.to_json))

    quotes = described_class.new(account: account, zip_code: '04538-133').perform

    expect(quotes.map { |quote| [quote.table.name, quote.value, quote.lead_days, quote.detail] }).to eq(
      [['Own delivery', 30.5, 1, '8,2 km by road'], ['Carrier', 39.9, 2, 'Greater SP']]
    )
    expect(Catalog::ZipDistance.find_by(origin: '01001000', destination: '04538133').km).to eq(8.2)
  end

  it 'estimates the distance when the route is down and keeps the minimum value' do
    stub_request(:get, route_url).to_return(status: 503)

    quote = described_class.new(account: account, zip_code: '04538133').perform.find { |item| item.table.name == 'Own delivery' }

    expect(quote.detail).to start_with('8,3 km estimated')
    expect(quote.value).to eq(30.75)
    expect(Catalog::ZipDistance.count).to eq(0)
  end

  it 'estimates without caching a road distance when a successful response contains no route' do
    stub_request(:get, route_url).to_return(json.merge(body: { code: 'NoRoute', routes: [] }.to_json))

    quote = described_class.new(account: account, zip_code: '04538133').perform.find { |item| item.table.name == 'Own delivery' }

    expect(quote.detail).to start_with('8,3 km estimated')
    expect(quote.value).to eq(30.75)
    expect(Catalog::ZipDistance.count).to eq(0)
  end

  it 'falls back to BrasilAPI and says why a table does not deliver' do
    stub_request(:get, 'https://cep.awesomeapi.com.br/json/20040020').to_return(status: 404)
    stub_request(:get, 'https://brasilapi.com.br/api/cep/v2/20040020')
      .to_return(json.merge(body: { location: { coordinates: { latitude: '-22.9035', longitude: '-43.1771' } } }.to_json))
    stub_request(:get, route_url).to_return(json.merge(body: { routes: [{ distance: 432_700 }] }.to_json))

    quotes = described_class.new(account: account, zip_code: '20040-020').perform

    expect(quotes.map { |quote| [quote.table.name, quote.value, quote.error] }).to eq(
      [['Carrier', nil, 'CEP 20040020 is in no range of Carrier'],
       ['Own delivery', nil, '432,7 km is past the maximum distance of 60,0 km']]
    )
    expect(Catalog::ZipCoordinate.find_by(zip_code: '20040020').source).to eq('brasilapi')
  end

  it 'refuses a CEP without 8 digits' do
    expect { described_class.new(account: account, zip_code: '0100').perform }
      .to raise_error(described_class::Unavailable, "CEP '0100' is invalid: type its 8 digits")
  end
end
