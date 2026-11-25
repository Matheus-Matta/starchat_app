require 'rails_helper'

RSpec.describe Catalog::MercadoPagoPaymentJob do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:sofa) { account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 2000, stock_quantity: 5 }]) }
  let(:order) do
    cart_service = Catalog::CartService.new(conversation: conversation, added_by: 'ai')
    cart_service.add_item(variant: sofa.default_variant)
    Catalog::OrderCreationService.new(cart: cart_service.cart, source: 'ai').perform
  end
  let(:payment) do
    { id: 'PAY01', status: 'processed', status_detail: 'accredited', amount: '2000.00', paid_amount: '2000.00',
      payment_method: { id: 'pix', type: 'bank_transfer' } }
  end
  let(:mp_order) { { id: 'ORD01', status: 'processed', external_reference: "starchats-order-#{order.id}", transactions: { payments: [payment] } } }

  before do
    create(:integrations_hook, :mercado_pago, account: account)
    stub_request(:get, 'https://api.mercadopago.com/v1/orders/ORD01')
      .to_return { { status: 200, body: mp_order.to_json, headers: { 'Content-Type' => 'application/json' } } }
  end

  it 'registers an accredited payment on its order once and thanks the customer' do
    2.times { described_class.perform_now(account.id, 'ORD01') }

    expect(order.reload).to have_attributes(paid_amount: 2000, payment_status: 'paid')
    expect(order.payments.sole).to have_attributes(payment_method: 'pix', reference: 'Mercado Pago PAY01', created_by: nil)
    expect(order.history.last).to include('event' => 'payment', 'source' => 'mercado_pago')
    expect(conversation.messages.outgoing.last.content).to eq('We received your payment of R$ 2.000,00 for order #1. Thank you!')
  end

  it 'rolls back the payment if saving the customer confirmation fails, then registers it once on retry' do
    allow(Account).to receive(:find).with(account.id).and_return(account)
    allow(account.catalog_orders).to receive(:find_by).with(id: order.id).and_return(order)
    allow(order).to receive(:conversation).and_return(conversation)
    allow(conversation.messages).to receive(:create!).and_raise(ActiveRecord::RecordInvalid.new(Message.new))

    expect { described_class.perform_now(account.id, 'ORD01') }.to raise_error(ActiveRecord::RecordInvalid)
    expect(order.reload.paid_amount).to eq(0)
    expect(order.payments).to be_empty

    allow(conversation.messages).to receive(:create!).and_call_original
    2.times { described_class.perform_now(account.id, 'ORD01') }

    expect(order.reload.payments.sole.amount).to eq(2000)
    expect(conversation.messages.outgoing.count).to eq(1)
  end

  it 'ignores an external reference with trailing data after a valid order ID' do
    mp_order[:external_reference] = "starchats-order-#{order.id}-legacy"

    expect { described_class.perform_now(account.id, 'ORD01') }.not_to change(order.payments, :count)
    expect(order.reload.paid_amount).to eq(0)
  end

  it 'ignores payments that are not accredited' do
    payment.merge!(status: 'action_required', status_detail: 'waiting_transfer')

    described_class.perform_now(account.id, 'ORD01')

    expect(order.reload.paid_amount).to eq(0)
  end
end
