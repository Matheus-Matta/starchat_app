require 'rails_helper'

RSpec.describe Catalog::CheckoutService do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:sofa) { account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 2000 }]) }
  let(:order) do
    cart_service = Catalog::CartService.new(conversation: conversation, added_by: 'agent')
    cart_service.add_item(variant: sofa.default_variant)
    cart_service.cart.update!(customer_document: '52998224725')
    Catalog::OrderCreationService.new(cart: cart_service.cart, source: 'agent', user: agent).perform
  end
  let(:checkout_url) { 'https://www.mercadopago.com.br/checkout/v1/redirect?order_id=ORD01' }

  it 'refuses Pix and card until Mercado Pago is connected' do
    expect { described_class.new(order: order, option_key: 'pix', sender: agent).perform }
      .to raise_error(CustomExceptions::Catalog::PaymentError, /Mercado Pago is not connected/)
  end

  context 'with Mercado Pago connected' do
    before { create(:integrations_hook, :mercado_pago, account: account) }

    it 'creates a Pix-only Checkout Pro link for what is left and sends it as a link button' do
      Catalog::OrderService.new(order: order, user: agent).add_payment(payment_method: 'cash', amount: '500')
      request = stub_request(:post, 'https://api.mercadopago.com/v1/orders')
                .with(headers: { 'Authorization' => 'Bearer APP_USR-token' }) do |req|
        body = JSON.parse(req.body)
        body.slice('type', 'processing_mode', 'total_amount', 'external_reference') ==
          { 'type' => 'online', 'processing_mode' => 'manual', 'total_amount' => '1500.00', 'external_reference' => "starchats-order-#{order.id}" } &&
          body['items'] == [{ 'external_code' => "order-#{order.id}", 'title' => 'Order #1', 'quantity' => 1, 'unit_price' => '1500.00' }] &&
          body['payer'] == { 'first_name' => conversation.contact.name, 'email' => conversation.contact.email.presence,
                             'identification' => { 'type' => 'CPF', 'number' => '52998224725' } }.compact &&
          body['config'] == { 'payment_method' => { 'not_allowed_types' => %w[credit_card debit_card ticket atm prepaid_card] } }
      end.to_return(status: 201, body: { id: 'ORD01', checkout_url: checkout_url }.to_json, headers: { 'Content-Type' => 'application/json' })

      described_class.new(order: order, option_key: 'pix', sender: agent).perform

      expect(request).to have_been_made
      expect(order.reload.checkout).to include('option' => 'pix', 'mp_order_id' => 'ORD01', 'url' => checkout_url, 'amount' => '1500.0')
      message = conversation.messages.last
      expect(message.content).to end_with(checkout_url)
      expect(message.content_attributes['cta_url']).to eq('url' => checkout_url, 'display_text' => 'Pay now')
    end

    it 'rejects a stale order that another request already paid in full' do
      stale_order = Catalog::Order.find(order.id)
      Catalog::OrderService.new(order: order, user: agent).add_payment(payment_method: 'cash', amount: '2000')
      request = stub_request(:post, 'https://api.mercadopago.com/v1/orders')

      expect { described_class.new(order: stale_order, option_key: 'pix', sender: agent).perform }
        .to raise_error(CustomExceptions::Catalog::PaymentError, /nothing left to pay/)
      expect(request).not_to have_been_requested
    end

    it 'does not publish a link when a partial payment changes the amount during the provider request' do
      request = stub_request(:post, 'https://api.mercadopago.com/v1/orders').to_return do
        live_order = Catalog::Order.find(order.id)
        Catalog::OrderService.new(order: live_order, user: agent).add_payment(payment_method: 'cash', amount: '500')
        { status: 201, body: { id: 'ORD01', checkout_url: checkout_url }.to_json, headers: { 'Content-Type' => 'application/json' } }
      end

      expect { described_class.new(order: order, option_key: 'pix', sender: agent).perform }
        .to raise_error(CustomExceptions::Catalog::PaymentError, /balance changed/)
      expect(request).to have_been_requested.once
      expect(order.reload).to have_attributes(balance_due: 1500, checkout: nil)
      expect(order.history.pluck('event')).to eq(%w[created payment])
      expect(conversation.messages.outgoing).to be_empty
    end

    it 'returns a payment error when the provider sends a non-object response' do
      stub_request(:post, 'https://api.mercadopago.com/v1/orders')
        .to_return(status: 201, body: 'null', headers: { 'Content-Type' => 'application/json' })

      expect { described_class.new(order: order, option_key: 'pix', sender: agent).perform }
        .to raise_error(CustomExceptions::Catalog::PaymentError, /did not create the payment link/)
      expect(order.reload.checkout).to be_nil
    end

    it 'explains a refused access token' do
      stub_request(:post, 'https://api.mercadopago.com/v1/orders')
        .to_return(status: 401, body: { errors: [{ code: 'invalid_credentials', message: 'invalid access token' }] }.to_json, headers: { 'Content-Type' => 'application/json' })

      expect { described_class.new(order: order, option_key: 'pix', sender: agent).perform }
        .to raise_error(CustomExceptions::Catalog::PaymentError, /refused the access token/)
    end

    it 'refuses an option the account turned off' do
      Catalog::PaymentOptions.new(account).update('credit_card' => { 'enabled' => false })

      expect { described_class.new(order: order, option_key: 'credit_card', sender: agent).perform }
        .to raise_error(CustomExceptions::Catalog::PaymentError)
    end
  end
end
