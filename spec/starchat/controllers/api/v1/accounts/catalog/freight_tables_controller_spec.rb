require 'rails_helper'

RSpec.describe 'Catalog freight tables API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:base_url) { "/api/v1/accounts/#{account.id}/catalog/freight_tables" }

  before { account.enable_features!('catalog') }

  it 'creates a table with CEP ranges and replaces them on update' do
    post base_url, params: { freight_table: { name: 'Carrier', kind: 'zip_range', lead_days: 5, zip_ranges_attributes: [
      { zip_start: '01000-000', zip_end: '09999-999', value: 39.9, label: 'Greater SP' }
    ] } }, headers: admin.create_new_auth_token, as: :json

    table = account.catalog_freight_tables.last
    range = table.zip_ranges.first
    expect(response.parsed_body['zip_ranges'].first.slice('zip_start', 'zip_end')).to eq('zip_start' => '01000000', 'zip_end' => '09999999')

    patch "#{base_url}/#{table.id}", params: { freight_table: { zip_ranges_attributes: [
      { id: range.id, _destroy: true }, { zip_start: '20000000', zip_end: '28999999', value: 89.9 }
    ] } }, headers: admin.create_new_auth_token, as: :json

    expect(table.zip_ranges.reload.pluck(:zip_start)).to eq(['20000000'])
  end

  it 'requires the origin and price per km of a distance table' do
    post base_url, params: { freight_table: { name: 'Own delivery', kind: 'distance' } }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'lets agents quote but not change the tables' do
    get "#{base_url}/quote", params: { zip_code: '01001-000' }, headers: agent.create_new_auth_token

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload']).to eq([])

    post base_url, params: { freight_table: { name: 'Carrier' } }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'answers why a CEP cannot be quoted' do
    get "#{base_url}/quote", params: { zip_code: 'abc' }, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to eq("CEP 'abc' is invalid: type its 8 digits")
  end
end
