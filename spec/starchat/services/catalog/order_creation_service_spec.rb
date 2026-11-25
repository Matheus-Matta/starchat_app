require 'rails_helper'

RSpec.describe Catalog::OrderCreationService do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:contact) { create(:contact, account: account, name: 'Ana Souza') }
  let(:conversation) { create(:conversation, account: account, contact: contact) }
  let(:sofa) { account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 2000, stock_quantity: 5 }]) }
  let(:assembly) do
    account.catalog_products.create!(name: 'Assembly', product_type: 'service', variants_attributes: [{ sku: 'ASSEMBLY', price: 150 }])
  end
  let(:cart_service) { Catalog::CartService.new(conversation: conversation, added_by: 'agent') }
  let(:address) { { 'zip_code' => '04538133', 'street' => 'Av. Faria Lima', 'number' => '3477', 'city' => 'São Paulo', 'state' => 'SP' } }

  it 'copies the cart into an order and closes the cart' do
    sofa_item = cart_service.add_item(variant: sofa.default_variant, quantity: 2)
    cart_service.add_item(variant: assembly.default_variant, parent_item: sofa_item)
    cart = cart_service.cart
    cart.update!(customer_document: '52998224725', delivery_address: address,
                 freight: { 'table_id' => 1, 'name' => 'Carrier', 'value' => '39.9', 'lead_days' => 3 })
    cart_service.choose_payment(payment_method: 'cash', pay_on_delivery: 'true', change_for: '5000')
    expect(cart_service.summary_text).to end_with('Payment on delivery: Cash (change for R$ 5.000,00)')

    order = described_class.new(cart: cart, source: 'agent', user: agent).perform

    expect(order).to have_attributes(number: 1, status: 'open', overall_status: 'open', payment_status: 'pending', customer_name: 'Ana Souza',
                                     customer_document: '52998224725', subtotal: 4150, freight_value: 39.9, total: 4189.9,
                                     seller: agent, created_by: agent, delivers?: true, payment_method: 'cash', pay_on_delivery: true,
                                     change_for: 5000)
    expect(order.billing_address).to eq(address)
    expect(order.items.map { |item| [item.sku, item.quantity, item.total, item.parent_item&.sku] })
      .to eq([['SOFA', 2, 4000, nil], ['ASSEMBLY', 1, 150, 'SOFA']])
    expect(order.history.first).to include('event' => 'created', 'user_name' => agent.name)
    expect(cart.reload.status).to eq('closed')
    expect(Conversations::ActivityMessageJob).to have_been_enqueued
  end

  it 'is picked up at the store when no freight was chosen' do
    cart_service.add_item(variant: sofa.default_variant)
    cart_service.cart.update!(delivery_address: address)

    order = described_class.new(cart: cart_service.cart, source: 'ai').perform

    expect(order.delivers?).to be(false)
    expect(order.seller).to be_nil
    expect(order.total).to eq(2000)
  end

  it 'numbers the orders of each account in sequence' do
    cart_service.add_item(variant: sofa.default_variant)
    described_class.new(cart: cart_service.cart, source: 'agent', user: agent).perform
    second = Catalog::CartService.new(conversation: conversation, added_by: 'agent')
    second.add_item(variant: sofa.default_variant)

    expect(described_class.new(cart: second.cart, source: 'agent', user: agent).perform.number).to eq(2)
  end

  it 'refuses an empty cart' do
    expect { described_class.new(cart: cart_service.cart, source: 'agent', user: agent).perform }
      .to raise_error(CustomExceptions::Catalog::OrderError, 'Add items to the cart before creating the order')
  end
end
