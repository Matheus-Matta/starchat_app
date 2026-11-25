require 'rails_helper'

RSpec.describe Starchat::Whatsapp::IncomingMessageBaseService do
  let(:channel) { create(:channel_whatsapp, sync_templates: false, validate_provider_config: false) }
  let(:status) do
    {
      'id' => 'wamid.not-persisted-yet',
      'status' => 'delivered',
      'timestamp' => '1700000600'
    }
  end

  before { channel.account.enable_features!(:whatsapp_campaign) }

  it 'defers a campaign status when neither a recipient nor a message is persisted yet' do
    expect do
      Whatsapp::IncomingMessageService.new(
        inbox: channel.inbox,
        params: { 'statuses' => [status] }.with_indifferent_access
      ).perform
    end.to have_enqueued_job(Campaigns::UpdateRecipientStatusJob).with(channel.inbox.id, status).on_queue('low')
  end

  it 'does not update a recipient from another inbox' do
    other_account = create(:account)
    other_channel = create(:channel_whatsapp, account: other_account, sync_templates: false, validate_provider_config: false)
    other_campaign = create(:campaign, account: other_account, inbox: other_channel.inbox, campaign_type: :one_off)
    other_recipient = CampaignRecipient.create!(
      account: other_account,
      campaign: other_campaign,
      contact: create(:contact, account: other_account),
      inbox: other_channel.inbox,
      status: :sent,
      source_id: status['id']
    )

    Whatsapp::IncomingMessageService.new(
      inbox: channel.inbox,
      params: { 'statuses' => [status] }.with_indifferent_access
    ).perform

    expect(other_recipient.reload).to be_sent
  end

  describe 'the Add button of a product card' do
    let(:sofa) { channel.account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 2000 }]) }
    let(:tap_params) do
      {
        'contacts' => [{ 'profile' => { 'name' => 'Ana' }, 'wa_id' => '5511999999999' }],
        'messages' => [{
          'from' => '5511999999999', 'id' => 'wamid.tap', 'timestamp' => '1700000000', 'type' => 'interactive',
          'interactive' => { 'type' => 'button_reply', 'button_reply' => { 'id' => "catalog_add:#{sofa.default_variant.id}", 'title' => 'Add' } }
        }]
      }.with_indifferent_access
    end

    it 'puts the product in the cart and says so in the message' do
      channel.account.enable_features!('catalog')

      Whatsapp::IncomingMessageService.new(inbox: channel.inbox, params: tap_params).perform

      conversation = channel.inbox.conversations.last
      expect(conversation.messages.last.content).to eq('Add: Sofa')
      expect(Catalog::Cart.open_for(conversation).items.map { |item| [item.sku, item.added_by] }).to eq([%w[SOFA customer]])
    end
  end

  describe 'catalog orders' do
    let(:order_params) do
      {
        'contacts' => [{ 'profile' => { 'name' => 'Ana' }, 'wa_id' => '5511999999999' }],
        'messages' => [{
          'from' => '5511999999999', 'id' => "wamid.order.#{SecureRandom.hex(4)}", 'timestamp' => '1700000000', 'type' => 'order',
          'order' => { 'catalog_id' => 'CAT-1', 'text' => 'Can you deliver tomorrow?',
                       'product_items' => [{ 'product_retailer_id' => 'SOFA', 'quantity' => '2', 'item_price' => '1990.00', 'currency' => 'BRL' }] }
        }]
      }.with_indifferent_access
    end

    before do
      channel.account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 2000 }])
    end

    it 'records the order and turns it into the conversation cart' do
      channel.account.enable_features!('catalog')

      Whatsapp::IncomingMessageService.new(inbox: channel.inbox, params: order_params).perform

      message = channel.inbox.messages.last
      expect(message.content).to eq('Can you deliver tomorrow?')
      expect(message.content_attributes['catalog_order']['items'].first).to include('sku' => 'SOFA', 'name' => 'Sofa')
      cart = Catalog::Cart.open_for(message.conversation)
      expect(cart.items.map { |item| [item.name, item.quantity, item.unit_price, item.added_by] }).to eq([['Sofa', 2, 1990, 'customer']])
    end

    it 'records the order without a cart when the catalog module is off' do
      Whatsapp::IncomingMessageService.new(inbox: channel.inbox, params: order_params).perform

      message = channel.inbox.messages.last
      expect(message.content_attributes['catalog_order']).to be_present
      expect(Catalog::Cart.open_for(message.conversation)).to be_nil
    end
  end
end
