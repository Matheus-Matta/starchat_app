require 'rails_helper'

RSpec.describe Catalog::ProductMessageService do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account) }
  let(:sofa) do
    account.catalog_products.create!(name: 'Sofa', category: account.catalog_categories.create!(name: 'Furniture'),
                                     variants_attributes: [{ sku: 'SOFA', price: 2000, promotional_price: 1800 }])
  end

  context 'with a WhatsApp Cloud inbox connected to a Meta catalog' do
    let(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
    let(:conversation) { create(:conversation, account: account, inbox: channel.inbox) }

    before { channel.update_columns(provider_config: channel.provider_config.merge('catalog_id' => 'CAT-1')) }

    it 'creates a native product message' do
      sofa.images.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'sofa.png', content_type: 'image/png')
      message = described_class.new(conversation: conversation, variants: [sofa.default_variant], sender: agent, text: 'Take a look').perform

      expect(message.content).to eq('Take a look')
      expect(message.content_attributes['catalog_items'])
        .to eq([{ 'sku' => 'SOFA', 'name' => 'Sofa', 'price' => '1800.0', 'category' => 'Furniture' }])
    end

    it 'opens the WhatsApp catalog when sending the whole catalog, with a product with an image as thumbnail' do
      sofa.images.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'sofa.png', content_type: 'image/png')
      lamp = account.catalog_products.create!(name: 'Lamp', variants_attributes: [{ sku: 'LAMP', price: 100 }])
      message = described_class.new(conversation: conversation, variants: [lamp.default_variant, sofa.default_variant], sender: agent,
                                    whole_catalog: true).perform

      expect(message.content).to eq('Browse our catalog and add what you like to your cart:')
      expect(message.content_attributes['catalog_message']).to eq('thumbnail_sku' => 'SOFA')
    end

    it 'sends a card with an Add button when a product has no image, since Meta only has products with one' do
      message = described_class.new(conversation: conversation, variants: [sofa.default_variant], sender: agent, text: 'Take a look').perform

      expect(message.content).to eq('Sofa — R$ 1.800,00')
      expect(message.content_attributes['catalog_add']).to eq('variant_id' => sofa.default_variant.id, 'button' => 'Add')
    end
  end

  context 'with any other inbox' do
    let(:conversation) { create(:conversation, account: account) }

    it 'sends the products as a text list' do
      message = described_class.new(conversation: conversation, variants: [sofa.default_variant], sender: agent).perform

      expect(message.content).to include('Sofa — R$ 1.800,00')
      expect(message.content_attributes['catalog_items']).to be_nil
    end

    it 'lists the products when sending the whole catalog' do
      message = described_class.new(conversation: conversation, variants: [sofa.default_variant], sender: agent, whole_catalog: true).perform

      expect(message.content).to include('Sofa — R$ 1.800,00')
      expect(message.content_attributes['catalog_message']).to be_nil
    end
  end

  it 'refuses more products than a WhatsApp message can carry' do
    variants = Array.new(described_class::MAX_PRODUCTS + 1) { sofa.default_variant }

    expect { described_class.new(conversation: create(:conversation, account: account), variants: variants, sender: agent).perform }
      .to raise_error(ArgumentError)
  end
end
