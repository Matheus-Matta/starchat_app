require 'rails_helper'

RSpec.describe 'Catalog WhatsApp inboxes API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let!(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:base_url) { "/api/v1/accounts/#{account.id}/catalog/whatsapp_inboxes" }

  before do
    stub_request(:get, /message_templates/)
    account.enable_features!('catalog')
  end

  it 'connects a Meta catalog to a WhatsApp Cloud inbox and syncs it' do
    get base_url, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([channel.inbox.id])

    expect do
      patch "#{base_url}/#{channel.inbox.id}", params: { catalog_id: ' CAT-1 ', catalog_product_url: 'https://shop.example/p/{sku}' },
                                               headers: admin.create_new_auth_token, as: :json
    end.to have_enqueued_job(Catalog::MetaCatalogSyncJob)

    expect(response.parsed_body.slice('catalog_id', 'catalog_product_url'))
      .to eq('catalog_id' => 'CAT-1', 'catalog_product_url' => 'https://shop.example/p/{sku}')
    expect(Catalog.whatsapp_catalog_id(channel.inbox.reload)).to eq('CAT-1')
  end

  it 'triggers a sync on demand' do
    expect { post "#{base_url}/#{channel.inbox.id}/sync", headers: admin.create_new_auth_token }
      .to have_enqueued_job(Catalog::MetaCatalogSyncJob).with(account, channel.inbox)
  end
end
