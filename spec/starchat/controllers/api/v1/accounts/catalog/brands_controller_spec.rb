require 'rails_helper'

RSpec.describe 'Catalog brands API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:base_url) { "/api/v1/accounts/#{account.id}/catalog/brands" }

  before { account.enable_features!('catalog') }

  it 'creates, renames and deletes brands with unique names' do
    post base_url, params: { brand: { name: 'Acme' } }, headers: admin.create_new_auth_token, as: :json
    brand_id = response.parsed_body['id']

    post base_url, params: { brand: { name: 'acme' } }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)

    patch "#{base_url}/#{brand_id}", params: { brand: { name: 'Acme Inc' } }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['name']).to eq('Acme Inc')

    delete "#{base_url}/#{brand_id}", headers: admin.create_new_auth_token
    expect(account.catalog_brands.count).to eq(0)
  end
end
