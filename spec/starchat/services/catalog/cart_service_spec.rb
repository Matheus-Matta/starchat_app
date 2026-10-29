require 'rails_helper'

RSpec.describe Catalog::CartService do
  subject(:service) { described_class.new(conversation: conversation, added_by: 'agent') }

  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:category) { account.catalog_categories.create!(name: 'Furniture') }
  let(:sofa) { account.catalog_products.create!(name: 'Sofa', category: category, variants_attributes: [{ sku: 'SOFA', price: 2000 }]) }
  let(:assembly) { account.catalog_products.create!(name: 'Assembly', product_type: 'service', variants_attributes: [{ sku: 'MONT', price: 150 }]) }

  before { account.catalog_rules.create!(kind: 'service', suggested_product: assembly, categories: [category], price: 120) }

  it 'keeps one open cart per conversation and merges repeated items' do
    service.add_item(variant: sofa.default_variant)
    described_class.new(conversation: conversation, added_by: 'ai').add_item(variant: sofa.default_variant, quantity: 2)

    expect(Catalog::Cart.where(conversation: conversation).count).to eq(1)
    expect(service.cart.items.reload.sole.quantity).to eq(3)
  end

  it 'prices and labels an item offered with a product by its rule' do
    product_item = service.add_item(variant: sofa.default_variant)
    service_item = service.add_item(variant: assembly.default_variant, parent_item: product_item)

    expect([service_item.kind, service_item.unit_price, service_item.parent_item]).to eq(['service', 120, product_item])
    expect(service.cart.reload.total).to eq(2120)
  end

  it 'suggests what the rules offer and the cart does not have yet' do
    product_item = service.add_item(variant: sofa.default_variant)
    expect(service.suggestions.map { |suggestion| suggestion[:variant] }).to eq([assembly.default_variant])

    service.add_item(variant: assembly.default_variant, parent_item: product_item)
    expect(service.suggestions).to be_empty
  end

  it 'replaces the cart with a WhatsApp order at the prices the customer saw' do
    service.add_item(variant: assembly.default_variant)
    sofa
    cart = service.replace_with_order([{ sku: 'SOFA', quantity: 2.to_d, price: 1990.to_d }, { sku: 'GONE', quantity: 1.to_d, price: 5.to_d }])

    expect(cart.items.map { |item| [item.name, item.quantity, item.unit_price, item.added_by] })
      .to eq([['Sofa', 2, 1990, 'customer'], ['GONE', 1, 5, 'customer']])
    expect(cart.customer_ordered_at).to be_present
  end

  it 'removes an item when its quantity drops to zero and writes a summary' do
    item = service.add_item(variant: sofa.default_variant, quantity: 2)
    expect(service.summary_text).to include('2x Sofa', 'R$ 4.000,00')

    service.update_quantity(item, 0)
    expect(service.cart.items).to be_empty
  end
end
