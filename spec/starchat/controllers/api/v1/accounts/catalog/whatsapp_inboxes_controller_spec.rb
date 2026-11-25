require 'rails_helper'

RSpec.describe 'Catalog WhatsApp inboxes API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let!(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:base_url) { "/api/v1/accounts/#{account.id}/catalog/whatsapp_inboxes" }
  let(:graph_url) { 'https://graph.facebook.com/v22.0' }
  let(:json) { { status: 200, headers: { 'Content-Type' => 'application/json' } } }
  let!(:commerce_settings) do
    stub_request(:post, "#{graph_url}/123456789/whatsapp_commerce_settings")
      .with(body: { is_catalog_visible: 'true', is_cart_enabled: 'true' }).to_return(json.merge(body: '{"success":true}'))
  end

  before do
    stub_request(:get, /message_templates/)
    account.enable_features!('catalog')
  end

  it 'lists the WhatsApp Cloud inboxes' do
    get base_url, headers: admin.create_new_auth_token

    expect(response.parsed_body['payload'].pluck('id')).to eq([channel.inbox.id])
  end

  it 'uses the catalog already connected to the WhatsApp Business account, shows it on the number and syncs it' do
    stub_request(:get, "#{graph_url}/123456789/product_catalogs").to_return(json.merge(body: { data: [{ id: 'CAT-1' }] }.to_json))

    expect { patch "#{base_url}/#{channel.inbox.id}", params: { enabled: true }, headers: admin.create_new_auth_token, as: :json }
      .to have_enqueued_job(Catalog::MetaCatalogSyncJob).with(account, channel.inbox)

    expect(response.parsed_body['catalog_id']).to eq('CAT-1')
    expect(commerce_settings).to have_been_made
  end

  it 'creates a catalog in the owning business and connects it when there is none' do
    stub_request(:get, "#{graph_url}/123456789/product_catalogs").to_return(json.merge(body: { data: [] }.to_json))
    stub_request(:get, "#{graph_url}/123456789?fields=owner_business_info")
      .to_return(json.merge(body: { owner_business_info: { id: 'BIZ' } }.to_json))
    create_catalog = stub_request(:post, "#{graph_url}/BIZ/owned_product_catalogs")
                     .with(body: { name: channel.inbox.name, vertical: 'commerce' }).to_return(json.merge(body: { id: 'CAT-2' }.to_json))
    connect = stub_request(:post, "#{graph_url}/123456789/product_catalogs").with(body: { catalog_id: 'CAT-2' }).to_return(json.merge(body: '{}'))

    patch "#{base_url}/#{channel.inbox.id}", params: { enabled: true }, headers: admin.create_new_auth_token, as: :json

    expect([create_catalog, connect]).to all(have_been_made)
    expect(Catalog.whatsapp_catalog_id(channel.inbox.reload)).to eq('CAT-2')
  end

  it 'tells why when Meta refuses' do
    stub_request(:get, "#{graph_url}/123456789/product_catalogs")
      .to_return(json.merge(status: 403, body: { error: { message: 'Missing catalog_management permission' } }.to_json))

    patch "#{base_url}/#{channel.inbox.id}", params: { enabled: true }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to eq('Meta did not connect the catalog: Missing catalog_management permission')
    expect(Catalog.whatsapp_catalog_id(channel.inbox.reload)).to be_nil
  end

  it 'disconnects the catalog and saves the product page URL' do
    channel.update_columns(provider_config: channel.provider_config.merge('catalog_id' => 'CAT-1'))

    patch "#{base_url}/#{channel.inbox.id}", params: { enabled: false, catalog_product_url: 'https://shop.example/p/{sku}' },
                                             headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body.slice('catalog_id', 'catalog_product_url'))
      .to eq('catalog_id' => nil, 'catalog_product_url' => 'https://shop.example/p/{sku}')
  end

  it 'triggers a sync on demand' do
    expect { post "#{base_url}/#{channel.inbox.id}/sync", headers: admin.create_new_auth_token }
      .to have_enqueued_job(Catalog::MetaCatalogSyncJob).with(account, channel.inbox)
  end
end
