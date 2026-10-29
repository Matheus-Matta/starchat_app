require 'rails_helper'

RSpec.describe 'Catalog imports API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:base_url) { "/api/v1/accounts/#{account.id}/catalog/imports" }

  before { account.enable_features!('catalog') }

  it 'queues a spreadsheet import and lists it' do
    file = fixture_file_upload(Rails.public_path.join('downloads/import-catalog-products-sample.csv'), 'text/csv')

    expect { post base_url, params: { import_file: file }, headers: admin.create_new_auth_token }.to have_enqueued_job(Catalog::ImportJob)

    get base_url, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].sole).to include('status' => 'pending', 'file_name' => 'import-catalog-products-sample.csv')
  end

  it 'rejects files that are not spreadsheets' do
    file = fixture_file_upload(Rails.root.join('spec/assets/avatar.png'), 'image/png')

    post base_url, params: { import_file: file }, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:unprocessable_entity)
  end
end
