require 'rails_helper'

RSpec.describe 'Catalog::CartService' do
  subject(:service) { Catalog::CartService.new(conversation: conversation, added_by: 'agent') }

  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:category) { account.catalog_categories.create!(name: 'Furniture') }
  let(:sofa) do
    account.catalog_products.create!(name: 'Sofa', category: category, variants_attributes: [{ sku: 'SOFA', price: 2000, stock_quantity: 10 }])
  end
  let(:assembly) { account.catalog_products.create!(name: 'Assembly', product_type: 'service', variants_attributes: [{ sku: 'MONT', price: 150 }]) }

  before { account.catalog_rules.create!(kind: 'service', suggested_product: assembly, categories: [category], price: 120) }

  it 'keeps one open cart per conversation and merges repeated items' do
    service.add_item(variant: sofa.default_variant)
    Catalog::CartService.new(conversation: conversation, added_by: 'ai').add_item(variant: sofa.default_variant, quantity: 2)

    expect(Catalog::Cart.where(conversation: conversation).count).to eq(1)
    expect(service.cart.items.reload.sole.quantity).to eq(3)
  end

  it 'reuses the cart when another request creates it after the initial lookup' do
    existing = service.cart
    allow(Catalog::Cart).to receive(:open_for).with(conversation).and_return(nil)
    concurrent_service = Catalog::CartService.new(conversation: conversation, added_by: 'agent')

    expect(concurrent_service.cart).to eq(existing)
    expect(Catalog::Cart.where(conversation: conversation).count).to eq(1)
  end

  it 'merges an addition made after another request loaded the empty cart' do
    stale_service = Catalog::CartService.new(conversation: conversation, added_by: 'agent')
    stale_service.cart.items.load
    service.add_item(variant: sofa.default_variant)

    stale_service.add_item(variant: sofa.default_variant, quantity: 2)

    expect(service.cart.items.reload.sole.quantity).to eq(3)
  end

  it 'rejects writes from a request that loaded the cart before it became an order' do
    item = service.add_item(variant: sofa.default_variant)
    cart = service.cart
    Catalog::OrderCreationService.new(cart: Catalog::Cart.find(cart.id), source: 'agent').perform

    expect { service.update_quantity(item, 2) }.to raise_error(CustomExceptions::Catalog::OrderError)
    expect { service.choose_payment(payment_method: 'cash') }.to raise_error(CustomExceptions::Catalog::OrderError)
    expect(cart.reload.payment_method).to be_nil
    expect(item.reload.quantity).to eq(1)
  end

  it 'invalidates checkout in the same transaction as an item change' do
    item = service.add_item(variant: sofa.default_variant)
    cart = service.cart
    cart.update!(checkout_step: 'payment')

    Catalog::Cart.transaction(requires_new: true) do
      service.update_quantity(item, 2)

      expect(Catalog::Cart.find(cart.id).checkout_step).to be_nil
      raise ActiveRecord::Rollback
    end

    expect(cart.reload.checkout_step).to eq('payment')
    expect(item.reload.quantity).to eq(1)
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

  describe 'limits' do
    let(:ai_service) { Catalog::CartService.new(conversation: conversation, added_by: 'ai') }
    let(:chair) { account.catalog_products.create!(name: 'Chair', variants_attributes: [{ sku: 'CHAIR', price: 100, stock_quantity: 3 }]) }

    it 'refuses quantities the product cannot be sold in' do
      variant = sofa.default_variant

      expect { service.add_item(variant: variant, quantity: 0) }
        .to raise_error(an_object_having_attributes(message: 'The quantity must be greater than zero'))
      expect { service.add_item(variant: variant, quantity: '1.5') }
        .to raise_error(an_object_having_attributes(message: 'Sofa is sold by the unit, so the quantity must be a whole number'))
      expect { service.add_item(variant: variant, quantity: Catalog::CartService::MAX_QUANTITY + 1) }
        .to raise_error(an_object_having_attributes(message: "At most #{Catalog::CartService::MAX_QUANTITY} units of an item per cart"))
    end

    it 'refuses products that are no longer for sale' do
      sofa.update!(active: false)

      expect { service.add_item(variant: sofa.default_variant) }
        .to raise_error(an_object_having_attributes(message: 'Sofa is not available for sale'))
    end

    it 'keeps Cosmos within the stock, counting what the cart already has, while agents can sell to order' do
      ai_service.add_item(variant: chair.default_variant, quantity: 2)

      expect { ai_service.add_item(variant: chair.default_variant, quantity: 2) }
        .to raise_error(an_object_having_attributes(message: 'Only 3 units of Chair are in stock'))
      expect(service.add_item(variant: chair.default_variant, quantity: 2).quantity).to eq(4)
    end

    it 'holds a kit to what the stock of its components allows' do
      kit = account.catalog_products.create!(name: 'Chair pair', product_type: 'kit', variants_attributes: [{ sku: 'PAIR', price: 180 }],
                                             kit_components_attributes: [{ variant_id: chair.default_variant.id, quantity: 2 }])

      expect(kit.default_variant.available_quantity).to eq(1)
      expect { ai_service.add_item(variant: kit.default_variant, quantity: 2) }
        .to raise_error(an_object_having_attributes(message: 'Only 1 units of Chair pair are in stock'))
    end

    it 'caps the number of items in the cart' do
      stub_const('Catalog::CartService::MAX_ITEMS', 1)
      service.add_item(variant: sofa.default_variant)

      expect { service.add_item(variant: chair.default_variant) }
        .to raise_error(an_object_having_attributes(message: 'The cart can have at most 1 items'))
    end
  end
end
