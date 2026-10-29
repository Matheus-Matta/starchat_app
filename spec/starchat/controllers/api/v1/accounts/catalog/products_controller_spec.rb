require 'rails_helper'

RSpec.describe 'Catalog products API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:base_url) { "/api/v1/accounts/#{account.id}/catalog/products" }

  before { account.enable_features!('catalog') }

  it 'is not available when the catalog feature is disabled' do
    account.disable_features!('catalog')

    get base_url, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:forbidden)
  end

  it 'lets agents browse products and services but not change them' do
    account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 1 }])
    account.catalog_products.create!(name: 'Assembly', product_type: 'service', variants_attributes: [{ sku: 'MONT', price: 1 }])

    get base_url, params: { kind: 'services' }, headers: agent.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('name')).to eq(['Assembly'])

    post base_url, params: { product: { name: 'X' } }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'creates, updates and deletes a product with its variants' do
    post base_url, headers: admin.create_new_auth_token, as: :json,
                   params: { product: { name: 'Shirt', product_type: 'variable', variants_attributes: [
                     { sku: 'S-M', price: 10, options: { 'Size' => 'M' } }, { sku: 'S-G', price: 12, options: { 'Size' => 'G' } }
                   ] } }
    expect(response).to have_http_status(:ok)
    product = response.parsed_body
    medium = product['variants'].find { |variant| variant['sku'] == 'S-M' }

    patch "#{base_url}/#{product['id']}", headers: admin.create_new_auth_token, as: :json,
                                          params: { product: { variants_attributes: [{ id: medium['id'], _destroy: true }] } }
    expect(response.parsed_body['variants'].pluck('sku')).to eq(['S-G'])
    expect(response.parsed_body['variants'].first['is_default']).to be(true)

    delete "#{base_url}/#{product['id']}", headers: admin.create_new_auth_token
    expect(account.catalog_products.count).to eq(0)
  end

  it 'upserts in bulk and reports the failing items' do
    post "#{base_url}/bulk_upsert", headers: admin.create_new_auth_token, as: :json,
                                    params: { products: [{ reference: 'A', name: 'A', variants: [{ sku: 'A', price: 1 }] },
                                                         { reference: 'B', name: 'B', variants: [{ sku: 'B', price: -1 }] }] }

    results = response.parsed_body['results']
    expect(results.first['id']).to be_present
    expect(results.second['errors']).to include('Variants price')
  end

  it 'returns what the rules offer with a product' do
    sofa = account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 1 }])
    cleaner = account.catalog_products.create!(name: 'Cleaner', variants_attributes: [{ sku: 'CLEAN', price: 30 }])
    account.catalog_rules.create!(kind: 'essential', scope: 'product', suggested_product: cleaner, products: [sofa])

    get "#{base_url}/#{sofa.id}/suggestions", headers: agent.create_new_auth_token

    expect(response.parsed_body['payload'].map { |suggestion| [suggestion['kind'], suggestion['name']] }).to eq([%w[essential Cleaner]])
  end

  it 'attaches and removes product images' do
    sofa = account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 1 }])

    post "#{base_url}/#{sofa.id}/images", headers: admin.create_new_auth_token,
                                          params: { images: [fixture_file_upload(Rails.root.join('spec/assets/avatar.png'), 'image/png')] }
    image_id = response.parsed_body['images'].sole['id']

    delete "#{base_url}/#{sofa.id}/images/#{image_id}", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:ok)
  end

  it 'sets a variant image and refuses files that are not images' do
    shirt = account.catalog_products.create!(name: 'Shirt', product_type: 'variable', variants_attributes: [{ sku: 'S-AZ', price: 1 }])
    variant = shirt.default_variant
    image_url = "#{base_url}/#{shirt.id}/variants/#{variant.id}/image"

    post image_url, headers: admin.create_new_auth_token,
                    params: { image: fixture_file_upload(Rails.root.join('spec/assets/avatar.png'), 'image/png') }
    expect(response.parsed_body['variants'].sole['image_url']).to be_present

    post image_url, headers: admin.create_new_auth_token,
                    params: { image: fixture_file_upload(Rails.public_path.join('downloads/import-catalog-products-sample.csv'), 'text/csv') }
    expect(response).to have_http_status(:unprocessable_entity)

    delete image_url, headers: admin.create_new_auth_token
    expect(response).to have_http_status(:ok)
  end
end
