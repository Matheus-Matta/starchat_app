require 'rails_helper'

RSpec.describe 'Contact catalog customer API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:contact) { create(:contact, account: account) }
  let(:base_url) { "/api/v1/accounts/#{account.id}/contacts/#{contact.id}" }

  before { account.enable_features!('catalog') }

  it 'saves the document and the addresses, keeping a single delivery address' do
    patch "#{base_url}/catalog_customer", params: { catalog_customer: { document: '11.222.333/0001-81' } },
                                          headers: agent.create_new_auth_token, as: :json
    expect(response.parsed_body).to include('person_type' => 'company', 'document_formatted' => '11.222.333/0001-81',
                                            'document_source' => 'agent')

    2.times do |index|
      post "#{base_url}/catalog_addresses", params: { catalog_address: { label: "A#{index}", zip_code: '01001-000', street: 'Praça da Sé',
                                                                         city: 'São Paulo', state: 'sp', is_default: true } },
                                            headers: agent.create_new_auth_token, as: :json
    end

    get "#{base_url}/catalog_customer", headers: agent.create_new_auth_token
    expect(response.parsed_body['addresses'].map { |address| address.values_at('label', 'is_default', 'state') })
      .to eq([['A1', true, 'SP'], ['A0', false, 'SP']])
  end

  it 'copies the first explicit document to open carts and preserves historical carts' do
    conversation = create(:conversation, account: account, contact: contact)
    open_cart = Catalog::Cart.create!(account: account, contact: contact, conversation: conversation, source: 'agent')
    closed_cart = Catalog::Cart.create!(account: account, contact: contact, conversation: conversation, source: 'agent', status: 'closed')

    patch "#{base_url}/catalog_customer", params: { catalog_customer: { document: '52998224725' } },
                                          headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(open_cart.reload.customer_document).to eq('52998224725')
    expect(closed_cart.reload.customer_document).to be_nil
  end

  it 'refuses an invalid document' do
    patch "#{base_url}/catalog_customer", params: { catalog_customer: { document: '123.456.789-00' } },
                                          headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'looks up the address of a CEP' do
    stub_request(:get, 'https://cep.awesomeapi.com.br/json/01001000')
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { address: 'Praça da Sé', district: 'Sé', city: 'São Paulo', state: 'SP', city_ibge: '3550308' }.to_json)

    get "/api/v1/accounts/#{account.id}/catalog/zip_codes/01001-000", headers: agent.create_new_auth_token

    expect(response.parsed_body).to eq('zip_code' => '01001000', 'street' => 'Praça da Sé', 'district' => 'Sé', 'city' => 'São Paulo',
                                       'state' => 'SP', 'city_ibge' => '3550308')
  end

  it 'edits addresses, the document and catalog items with an API access token' do
    admin = create(:user, account: account, role: :administrator)
    headers = { api_access_token: admin.access_token.token }

    post "#{base_url}/catalog_addresses", params: { catalog_address: { zip_code: '01001000', street: 'Praça da Sé', city: 'São Paulo',
                                                                       state: 'SP' } }, headers: headers, as: :json
    patch "#{base_url}/catalog_customer", params: { catalog_customer: { document: '52998224725' } }, headers: headers, as: :json
    post "/api/v1/accounts/#{account.id}/catalog/products", params: { product: { name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 10 }] } },
                                                            headers: headers, as: :json

    expect(contact.catalog_addresses.count).to eq(1)
    expect(contact.reload.catalog_customer_profile.document_source).to eq('agent')
    expect(account.catalog_products.find_by(name: 'Sofa')).to be_present
  end
end
