require 'rails_helper'

RSpec.describe 'Catalog::MetaCatalogSyncJob' do
  let(:account) { create(:account) }
  let(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }

  before do
    stub_request(:get, /message_templates/)
    Redis::Alfred.delete(format(Catalog::MetaCatalogSyncJob::PENDING_KEY, account_id: account.id))
  end

  it 'schedules a single delayed sync for a burst of catalog changes' do
    channel.update_columns(provider_config: channel.provider_config.merge('catalog_id' => 'CAT-1'))

    expect do
      3.times { |index| account.catalog_products.create!(name: "P#{index}", variants_attributes: [{ sku: "P#{index}", price: 1 }]) }
    end.to have_enqueued_job(Catalog::MetaCatalogSyncJob).exactly(:once)
  end

  it 'schedules nothing when no inbox has a Meta catalog' do
    channel

    expect { Catalog::MetaCatalogSyncJob.schedule(account) }.not_to have_enqueued_job(Catalog::MetaCatalogSyncJob)
  end
end
