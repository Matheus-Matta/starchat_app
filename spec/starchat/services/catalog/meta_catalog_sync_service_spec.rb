require 'rails_helper'

RSpec.describe Catalog::MetaCatalogSyncService do
  subject(:service) { described_class.new(inbox: channel.inbox) }

  let(:account) { create(:account) }
  let(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:batch_url) { 'https://graph.facebook.com/v22.0/CAT-1/items_batch' }
  let(:sofa) do
    account.catalog_products.create!(name: 'Sofa', description: '<p>Comfy</p>',
                                     variants_attributes: [{ sku: 'SOFA', price: 2000, promotional_price: 1800, stock_quantity: 0 }])
  end

  before do
    stub_request(:get, /message_templates/)
    channel.update_columns(provider_config: channel.provider_config.merge('catalog_id' => 'CAT-1'))
    sofa.images.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'sofa.png', content_type: 'image/png')
    account.catalog_products.create!(name: 'No image', variants_attributes: [{ sku: 'NOIMG', price: 1 }])
    account.catalog_products.create!(name: 'Retired', active: false, variants_attributes: [{ sku: 'OLD', price: 1 }])
  end

  it 'upserts sellable variants with an image, deletes unsellable ones and records the result' do
    request = stub_request(:post, batch_url).with do |req|
      requests = JSON.parse(req.body)['requests']
      sofa_item = requests.find { |item| item['data']['id'] == 'SOFA' }
      sofa_item['method'] == 'UPDATE' && sofa_item['data'].values_at('price', 'sale_price', 'availability', 'description') ==
        ['2000.00 BRL', '1800.00 BRL', 'out of stock', 'Comfy'] &&
        requests.find { |item| item['data']['id'] == 'OLD' }['method'] == 'DELETE' &&
        requests.none? { |item| item['data']['id'] == 'NOIMG' }
    end.to_return(status: 200, body: '{}', headers: { 'Content-Type' => 'application/json' })

    service.perform

    expect(request).to have_been_made.once
    expect(channel.reload.provider_config['catalog_sync']).to include('synced' => 1, 'skipped_without_image' => ['NOIMG'])
  end

  it 'links items to the product page template when the inbox has one' do
    channel.update_columns(provider_config: channel.provider_config.merge('catalog_product_url' => 'https://shop.example/p/{sku}'))
    request = stub_request(:post, batch_url).with do |req|
      JSON.parse(req.body)['requests'].find { |item| item['data']['id'] == 'SOFA' }['data']['link'] == 'https://shop.example/p/SOFA'
    end.to_return(status: 200, body: '{}', headers: { 'Content-Type' => 'application/json' })

    service.perform

    expect(request).to have_been_made
  end

  it 'reports a kit as unavailable when one of its components is out of stock' do
    kit = account.catalog_products.create!(
      name: 'Sofa kit', product_type: 'kit',
      variants_attributes: [{ sku: 'SOFA-KIT', price: 3500 }],
      kit_components_attributes: [{ variant_id: sofa.default_variant.id, quantity: 2 }]
    )
    kit.images.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'kit.png', content_type: 'image/png')
    request = stub_request(:post, batch_url).with do |req|
      item = JSON.parse(req.body)['requests'].find { |entry| entry['data']['id'] == 'SOFA-KIT' }
      item['data']['availability'] == 'out of stock'
    end.to_return(status: 200, body: '{}', headers: { 'Content-Type' => 'application/json' })

    service.perform

    expect(request).to have_been_made.once
  end

  it 'does not restore a disconnected catalog when an in-flight sync finishes' do
    stub_request(:post, batch_url).to_return do
      live_channel = Channel::Whatsapp.find(channel.id)
      live_channel.update_columns(provider_config: live_channel.provider_config.except('catalog_id').merge('catalog_product_url' => 'https://shop.test/new'))
      { status: 200, body: '{}', headers: { 'Content-Type' => 'application/json' } }
    end

    service.perform

    expect(channel.reload.provider_config).to include('catalog_product_url' => 'https://shop.test/new')
    expect(channel.provider_config).not_to include('catalog_id', 'catalog_sync')
  end

  it 'records a timeout as a sync error' do
    stub_request(:post, batch_url).to_timeout

    expect { service.perform }.to raise_error(described_class::Error)
    expect(channel.reload.provider_config['catalog_sync']['error']).to be_present
  end

  it 'ignores a queued deletion after the SKU is back in the local catalog' do
    request = stub_request(:post, batch_url)

    Catalog::MetaCatalogDeleteJob.perform_now(account, ['SOFA'])

    expect(request).not_to have_been_requested
  end

  it 'records and raises the error Meta returns' do
    stub_request(:post, batch_url).to_return(status: 400, body: { error: { message: 'Invalid catalog' } }.to_json,
                                             headers: { 'Content-Type' => 'application/json' })

    expect { service.perform }.to raise_error(described_class::Error, 'Invalid catalog')
    expect(channel.reload.provider_config['catalog_sync']['error']).to eq('Invalid catalog')
  end
end
