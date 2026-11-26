require 'rails_helper'

# The synced catalog from end to end, against a fake Meta that keeps what it receives:
# connecting the inbox, syncing, catalog edits, sending products and the catalog to the
# customer, and the order the customer builds from it in WhatsApp.
RSpec.describe 'Meta catalog synced with WhatsApp', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:graph_url) { 'https://graph.facebook.com' }
  let(:json_headers) { { 'Content-Type' => 'application/json' } }
  # Only the jobs of the flow run, so the fake Meta sees exactly what the catalog sends.
  let(:flow_jobs) do
    names = %w[Catalog::MetaCatalogSyncJob Catalog::MetaCatalogDeleteJob SendReplyJob]
    ->(job) { names.include?(job.class.name) }
  end
  # What the fake Meta holds: the catalog items by retailer id and the messages sent through it.
  let(:meta_items) { {} }
  let(:sent_messages) { [] }
  let(:customer) { create(:contact, account: account, phone_number: '+5511999999999') }
  let(:conversation) do
    create(:conversation, account: account, inbox: inbox, contact: customer,
                          contact_inbox: create(:contact_inbox, contact: customer, inbox: inbox, source_id: '5511999999999'))
  end
  let(:sofa) do
    account.catalog_products.create!(name: 'Sofá Retrátil', product_type: 'variable', category: account.catalog_categories.create!(name: 'Móveis'),
                                     variants_attributes: [
                                       { sku: 'SOFA-CINZA', name: 'Cinza', options: { 'Cor' => 'Cinza' }, price: 2499, promotional_price: 2299,
                                         stock_quantity: 5, is_default: true },
                                       { sku: 'SOFA-AZUL', name: 'Azul', options: { 'Cor' => 'Azul' }, price: 2599, stock_quantity: 0 }
                                     ])
  end
  let(:lamp) { account.catalog_products.create!(name: 'Luminária', variants_attributes: [{ sku: 'LAMP', price: 199 }]) }
  let(:no_image) { account.catalog_products.create!(name: 'Sem foto', variants_attributes: [{ sku: 'NOIMG', price: 10 }]) }

  before do
    account.enable_features!('catalog')
    stub_request(:get, /message_templates/)
    Redis::Alfred.delete(format(Catalog::MetaCatalogSyncJob::PENDING_KEY, account_id: account.id))
    [sofa, lamp].each do |product|
      product.images.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: "#{product.id}.png", content_type: 'image/png')
    end
    no_image

    stub_request(:get, "#{graph_url}/v22.0/123456789/product_catalogs").to_return(status: 200, headers: json_headers, body: { data: [] }.to_json)
    stub_request(:get, "#{graph_url}/v22.0/123456789?fields=owner_business_info")
      .to_return(status: 200, headers: json_headers, body: { owner_business_info: { id: 'BIZ' } }.to_json)
    stub_request(:post, "#{graph_url}/v22.0/BIZ/owned_product_catalogs").to_return(status: 200, headers: json_headers, body: { id: 'CAT-1' }.to_json)
    stub_request(:post, "#{graph_url}/v22.0/123456789/product_catalogs").to_return(status: 200, headers: json_headers, body: '{}')
    stub_request(:post, "#{graph_url}/v22.0/123456789/whatsapp_commerce_settings").to_return(status: 200, headers: json_headers, body: '{}')
    stub_request(:post, "#{graph_url}/v22.0/CAT-1/items_batch").to_return do |request|
      JSON.parse(request.body)['requests'].each do |item|
        item['method'] == 'DELETE' ? meta_items.delete(item['data']['id']) : meta_items[item['data']['id']] = item['data']
      end
      { status: 200, headers: json_headers, body: '{}' }
    end
    stub_request(:post, %r{#{graph_url}/v\d+\.0/123456789/messages}).to_return do |request|
      sent_messages << JSON.parse(request.body)
      { status: 200, headers: json_headers, body: { messages: [{ id: "wamid.#{sent_messages.size}" }] }.to_json }
    end

    perform_enqueued_jobs(only: flow_jobs) do
      patch "/api/v1/accounts/#{account.id}/catalog/whatsapp_inboxes/#{inbox.id}",
            params: { enabled: true }, headers: admin.create_new_auth_token, as: :json
    end
  end

  it 'creates the catalog at Meta and syncs every sellable variant with an image' do
    expect(Catalog.whatsapp_catalog_id(inbox.reload)).to eq('CAT-1')
    expect(meta_items.keys).to contain_exactly('SOFA-CINZA', 'SOFA-AZUL', 'LAMP')
    expect(meta_items['SOFA-CINZA']).to include('title' => 'Sofá Retrátil - Cinza', 'price' => '2499.00 BRL', 'sale_price' => '2299.00 BRL',
                                                'availability' => 'in stock', 'item_group_id' => "product-#{sofa.id}")
    expect(meta_items['SOFA-AZUL']).to include('availability' => 'out of stock', 'item_group_id' => "product-#{sofa.id}")
    expect(meta_items['LAMP']['image_link']).to be_present
    expect(channel.reload.provider_config['catalog_sync']).to include('synced' => 3, 'skipped_without_image' => ['NOIMG'])
  end

  it 'keeps Meta in step with catalog edits' do
    perform_enqueued_jobs(only: flow_jobs) do
      sofa.variants.find_by(sku: 'SOFA-CINZA').update!(promotional_price: nil, price: 2399)
    end
    expect(meta_items['SOFA-CINZA']).to include('price' => '2399.00 BRL')
    expect(meta_items['SOFA-CINZA']).not_to have_key('sale_price')
    perform_enqueued_jobs(only: flow_jobs) { lamp.update!(active: false) }
    expect(meta_items).not_to have_key('LAMP')

    perform_enqueued_jobs(only: flow_jobs) { sofa.variants.find_by(sku: 'SOFA-AZUL').destroy! }
    expect(meta_items.keys).to eq(['SOFA-CINZA'])
  end

  it 'replaces the old retailer ID after a SKU is renamed' do
    perform_enqueued_jobs(only: flow_jobs) { lamp.default_variant.update!(sku: 'LAMP-NEW') }

    expect(meta_items).to have_key('LAMP-NEW')
    expect(meta_items).not_to have_key('LAMP')
  end

  context 'when selling in the conversation' do
    before { create(:message, conversation: conversation, message_type: :incoming, content: 'Oi, quero ver os sofás') }

    it 'sends products as native cards that point to items Meta has' do
      perform_enqueued_jobs(only: flow_jobs) do
        post "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/catalog_cart/send_products",
             params: { variant_ids: sofa.variants.pluck(:id) + [lamp.default_variant.id] }, headers: admin.create_new_auth_token, as: :json
      end

      interactive = sent_messages.last['interactive']
      skus = interactive['action']['sections'].flat_map { |section| section['product_items'].pluck('product_retailer_id') }
      expect(interactive).to include('type' => 'product_list')
      expect(interactive['action']['catalog_id']).to eq('CAT-1')
      expect(skus).to all(satisfy { |sku| meta_items.key?(sku) })
    end

    it 'sends the whole catalog as the WhatsApp catalog message' do
      perform_enqueued_jobs(only: flow_jobs) do
        post "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/catalog_cart/send_products",
             params: { variant_ids: [no_image.default_variant.id, lamp.default_variant.id], whole_catalog: true },
             headers: admin.create_new_auth_token, as: :json
      end

      interactive = sent_messages.last['interactive']
      expect(interactive).to include('type' => 'catalog_message')
      expect(interactive['action']).to eq('name' => 'catalog_message', 'parameters' => { 'thumbnail_product_retailer_id' => 'LAMP' })
      expect(meta_items).to have_key('LAMP')
      expect(conversation.messages.outgoing.last.content).to eq('Browse our catalog and add what you like to your cart:')
    end

    it 'turns the order the customer builds in the WhatsApp cart into the conversation cart' do
      order = { 'catalog_id' => 'CAT-1', 'product_items' => meta_items.values_at('SOFA-CINZA', 'LAMP').map do |item|
        { 'product_retailer_id' => item['id'], 'quantity' => '1', 'currency' => 'BRL',
          'item_price' => (item['sale_price'] || item['price']).to_d }
      end }
      params = { 'contacts' => [{ 'profile' => { 'name' => customer.name }, 'wa_id' => '5511999999999' }],
                 'messages' => [{ 'from' => '5511999999999', 'id' => 'wamid.order', 'timestamp' => Time.current.to_i.to_s, 'type' => 'order',
                                  'order' => order }] }.with_indifferent_access

      Whatsapp::IncomingMessageService.new(inbox: inbox, params: params).perform

      cart = Catalog::Cart.open_for(conversation)
      expect(cart.items.map { |item| [item.sku, item.quantity, item.unit_price, item.added_by] })
        .to contain_exactly(['SOFA-CINZA', 1, 2299, 'customer'], ['LAMP', 1, 199, 'customer'])
      expect(conversation.messages.incoming.last.content).to eq('Order sent with 2 items')
    end
  end

  it 'stops sending native messages once the inbox is disconnected' do
    patch "/api/v1/accounts/#{account.id}/catalog/whatsapp_inboxes/#{inbox.id}",
          params: { enabled: false }, headers: admin.create_new_auth_token, as: :json
    message = Catalog::ProductMessageService.new(conversation: conversation, variants: [lamp.default_variant], sender: admin,
                                                 whole_catalog: true).perform

    expect(message.content_attributes).not_to have_key('catalog_message')
    expect(message.content).to include('Luminária')
  end
end
