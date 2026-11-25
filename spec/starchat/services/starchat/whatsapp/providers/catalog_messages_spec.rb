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

  it 'sends a payment link as a link button, without the link in the text' do
    url = 'https://www.mercadopago.com.br/checkout/v1/redirect?pref_id=1'
    message = create(:message, conversation: conversation, message_type: :outgoing, content: "Pay order #1:\n#{url}",
                               content_attributes: { cta_url: { url: url, display_text: 'Pay now' } })
    stub_request(:post, messages_url).with(body: hash_including(
      type: 'interactive',
      interactive: { type: 'cta_url', body: { text: 'Pay order #1:' }, action: { name: 'cta_url', parameters: { display_text: 'Pay now', url: url } } }
    )).to_return(success)

    expect(service.send_message('5511999999999', message)).to eq('wamid.catalog')
  end

  it 'sends a sales step list with descriptions' do
    rows = [{ id: 'freight:1', title: 'Carrier', description: 'R$ 39,90 · 3 business days' }]
    message = create(:message, conversation: conversation, message_type: :outgoing, content: 'Choose the delivery:',
                               content_attributes: { catalog_list: { button: 'Delivery options', rows: rows } })
    stub_request(:post, messages_url).with(body: hash_including(
      interactive: { type: 'list', body: { text: 'Choose the delivery:' }, action: { button: 'Delivery options', sections: [{ rows: rows }] } }
    )).to_return(success)

    expect(service.send_message('5511999999999', message)).to eq('wamid.catalog')
  end

  it 'sends a product card with its Add button' do
    message = create(:message, conversation: conversation, message_type: :outgoing, content: 'Sofa — R$ 1.800,00',
                               content_attributes: { catalog_add: { variant_id: 7, button: 'Add', image_url: 'https://cdn.test/sofa.png' } })
    stub_request(:post, messages_url).with(body: hash_including(
      interactive: { type: 'button', body: { text: 'Sofa — R$ 1.800,00' }, header: { type: 'image', image: { link: 'https://cdn.test/sofa.png' } },
                     action: { buttons: [{ type: 'reply', reply: { id: 'catalog_add:7', title: 'Add' } }] } }
    )).to_return(success)

    expect(service.send_message('5511999999999', message)).to eq('wamid.catalog')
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

  it 'sends the whole catalog as a catalog message' do
    message = create(:message, conversation: conversation, message_type: :outgoing, content: 'Browse our catalog',
                               content_attributes: { catalog_message: { thumbnail_sku: 'SOFA' } })
    request = stub_request(:post, messages_url).with(body: hash_including(
      type: 'interactive',
      interactive: { type: 'catalog_message', body: { text: 'Browse our catalog' },
                     action: { name: 'catalog_message', parameters: { thumbnail_product_retailer_id: 'SOFA' } } }
    )).to_return(success)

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
