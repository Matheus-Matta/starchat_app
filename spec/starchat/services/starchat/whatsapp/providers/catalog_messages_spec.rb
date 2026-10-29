require 'rails_helper'

describe Starchat::Whatsapp::Providers::CatalogMessages do
  subject(:service) { Whatsapp::Providers::WhatsappCloudService.new(whatsapp_channel: channel) }

  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:conversation) { create(:conversation, account: channel.account, inbox: channel.inbox) }
  let(:messages_url) { 'https://graph.facebook.com/v24.0/123456789/messages' }
  let(:success) { { status: 200, body: { messages: [{ id: 'wamid.catalog' }] }.to_json, headers: { 'Content-Type' => 'application/json' } } }

  before do
    stub_request(:get, /message_templates/)
    channel.update_columns(provider_config: channel.provider_config.merge('catalog_id' => 'CAT-1'))
  end

  it 'sends one product as a single product message' do
    message = create(:message, conversation: conversation, message_type: :outgoing, content: 'Our best seller',
                               content_attributes: { catalog_items: [{ sku: 'SOFA', name: 'Sofa', category: 'Furniture' }] })
    stub_request(:post, messages_url).with(body: hash_including(
      type: 'interactive',
      interactive: { type: 'product', body: { text: 'Our best seller' }, action: { catalog_id: 'CAT-1', product_retailer_id: 'SOFA' } }
    )).to_return(success)

    expect(service.send_message('5511999999999', message)).to eq('wamid.catalog')
  end

  it 'sends several products as a multi-product message grouped by category' do
    items = [{ sku: 'SOFA', category: 'Furniture' }, { sku: 'LAMP', category: 'Lighting' }, { sku: 'RUG' }]
    message = create(:message, conversation: conversation, message_type: :outgoing, content: 'Options', content_attributes: { catalog_items: items })
    request = stub_request(:post, messages_url).with do |req|
      interactive = JSON.parse(req.body)['interactive']
      interactive['type'] == 'product_list' && interactive['header'] == { 'type' => 'text', 'text' => 'Products' } &&
        interactive['action']['sections'] == [
          { 'title' => 'Furniture', 'product_items' => [{ 'product_retailer_id' => 'SOFA' }] },
          { 'title' => 'Lighting', 'product_items' => [{ 'product_retailer_id' => 'LAMP' }] },
          { 'title' => 'Other', 'product_items' => [{ 'product_retailer_id' => 'RUG' }] }
        ]
    end.to_return(success)

    service.send_message('5511999999999', message)

    expect(request).to have_been_made
  end

  it 'leaves other messages to the regular sender' do
    message = create(:message, conversation: conversation, message_type: :outgoing, content: 'Hello')
    request = stub_request(:post, 'https://graph.facebook.com/v13.0/123456789/messages')
              .with(body: hash_including(type: 'text', text: { body: 'Hello' })).to_return(success)

    service.send_message('5511999999999', message)

    expect(request).to have_been_made
  end
end
