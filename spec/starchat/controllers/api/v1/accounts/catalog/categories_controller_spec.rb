require 'rails_helper'

RSpec.describe 'Catalog categories API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:base_url) { "/api/v1/accounts/#{account.id}/catalog/categories" }

  before { account.enable_features!('catalog') }

  it 'creates nested categories and lists them with their path and product count' do
    post base_url, params: { category: { name: 'Furniture' } }, headers: admin.create_new_auth_token, as: :json
    parent_id = response.parsed_body['id']
    post base_url, params: { category: { name: 'Living', parent_id: parent_id } }, headers: admin.create_new_auth_token, as: :json
    account.catalog_products.create!(name: 'Sofa', category_id: response.parsed_body['id'], variants_attributes: [{ sku: 'S', price: 1 }])

    get base_url, headers: admin.create_new_auth_token

    expect(response.parsed_body['payload'].map { |category| [category['path'], category['products_count']] })
      .to contain_exactly(['Furniture', 0], ['Furniture > Living', 1])
  end

  it 'refuses to delete a category with subcategories' do
    child = Catalog::Category.find_or_create_by_path!(account, 'Furniture > Living')

    delete "#{base_url}/#{child.parent_id}", headers: admin.create_new_auth_token

    expect(response).to have_http_status(:unprocessable_entity)
  end
end
