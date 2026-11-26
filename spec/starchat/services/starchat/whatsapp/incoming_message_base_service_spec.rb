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

    it 'does not replay an already stored order after the agent edits the cart' do
      channel.account.enable_features!('catalog')
      Whatsapp::IncomingMessageService.new(inbox: channel.inbox, params: order_params).perform
      cart = Catalog::Cart.open_for(channel.inbox.conversations.sole)
      cart.items.sole.update!(quantity: 3)

      Whatsapp::IncomingMessageService.new(inbox: channel.inbox, params: order_params).perform

      expect(cart.items.reload.sole.quantity).to eq(3)
      expect(channel.inbox.messages.where(source_id: order_params[:messages].first[:id]).count).to eq(1)
    end

    [false, true].each do |closed|
      it "records an older order without replacing the newer cart (closed: #{closed})" do
        channel.account.enable_features!('catalog')
        Whatsapp::IncomingMessageService.new(inbox: channel.inbox, params: order_params).perform
        conversation = channel.inbox.conversations.sole
        cart = Catalog::Cart.open_for(conversation)
        cart.update!(status: 'closed') if closed
        delayed = order_params.deep_dup
        delayed_id = "#{order_params[:messages].first[:id]}.delayed"
        delayed[:messages].first.merge!(id: delayed_id, timestamp: '1699999900')
        delayed[:messages].first[:order][:product_items].first[:quantity] = '1'

        Whatsapp::IncomingMessageService.new(inbox: channel.inbox, params: delayed).perform

        expect(channel.inbox.messages.exists?(source_id: delayed_id)).to be(true)
        expect(Catalog::Cart.where(conversation: conversation)).to contain_exactly(cart)
        expect(cart.items.reload.sole.quantity).to eq(2)
        expect(cart.reload.customer_ordered_at.to_i).to eq(1_700_000_000)
      end
    end

    [{ item_price: 'unavailable' }, { quantity: '0' }, { currency: 'USD' }].each do |invalid_fields|
      it "keeps the cart and records the message when an order contains #{invalid_fields.inspect}" do
        channel.account.enable_features!('catalog')
        Whatsapp::IncomingMessageService.new(inbox: channel.inbox, params: order_params).perform
        cart = Catalog::Cart.open_for(channel.inbox.conversations.sole)
        invalid_order = order_params.deep_dup
        invalid_id = "#{order_params[:messages].first[:id]}.invalid"
        invalid_order[:messages].first.merge!(id: invalid_id, timestamp: '1700000100')
        order = invalid_order[:messages].first[:order]
        order.delete(:text)
        order[:product_items] << order[:product_items].first.merge(invalid_fields)

        Whatsapp::IncomingMessageService.new(inbox: channel.inbox, params: invalid_order).perform

        expect(channel.inbox.messages.find_by!(source_id: invalid_id).content).to eq(I18n.t('catalog.whatsapp.order_unusable'))
        expect(cart.items.reload.sole.quantity).to eq(2)
        expect(cart.reload.customer_ordered_at.to_i).to eq(1_700_000_000)
      end
    end

    it 'records the order without a cart when the catalog module is off' do
      Whatsapp::IncomingMessageService.new(inbox: channel.inbox, params: order_params).perform

      message = channel.inbox.messages.last
      expect(message.content_attributes['catalog_order']).to be_present
      expect(Catalog::Cart.open_for(message.conversation)).to be_nil
    end
  end
end
