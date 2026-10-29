require 'rails_helper'

RSpec.describe 'Catalog rules API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:base_url) { "/api/v1/accounts/#{account.id}/catalog/rules" }
  let(:category) { account.catalog_categories.create!(name: 'Furniture') }
  let(:assembly) { account.catalog_products.create!(name: 'Assembly', product_type: 'service', variants_attributes: [{ sku: 'MONT', price: 150 }]) }

  before { account.enable_features!('catalog') }

  it 'creates and lists a rule with its criteria' do
    post base_url, headers: admin.create_new_auth_token, as: :json,
                   params: { rule: { kind: 'service', suggested_product_id: assembly.id, category_ids: [category.id], price_min: 500, price: 120 } }
    expect(response).to have_http_status(:ok)

    get base_url, headers: admin.create_new_auth_token
    rule = response.parsed_body['payload'].sole
    expect(rule.slice('kind', 'scope', 'price')).to eq('kind' => 'service', 'scope' => 'category', 'price' => '120.0')
    expect(rule['categories'].pluck('name')).to eq(['Furniture'])
  end

  it 'keeps the rule unchanged when an update leaves it without criteria' do
    rule = account.catalog_rules.create!(kind: 'service', suggested_product: assembly, categories: [category])

    patch "#{base_url}/#{rule.id}", params: { rule: { category_ids: [] } }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(rule.reload.category_ids).to eq([category.id])
  end
end
