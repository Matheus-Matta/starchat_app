require 'rails_helper'

# Sales management fed deliberate faults: wrong values, steps out of order, Mercado Pago down or
# answering garbage, and payments that don't match their order. Each fault must leave the order
# as it was, or reach a person, never fail silently or half-way.
RSpec.describe 'Catalog sales under deliberate faults' do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account, status: :pending) }
  let(:sofa) { account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 2000, stock_quantity: 5 }]) }
  let(:order) do
    cart_service = Catalog::CartService.new(conversation: conversation, added_by: 'agent')
    cart_service.add_item(variant: sofa.default_variant)
    Catalog::OrderCreationService.new(cart: cart_service.cart, source: 'agent', user: agent).perform
  end
  let(:service) { Catalog::OrderService.new(order: order, user: agent) }
  let(:json) { { 'Content-Type' => 'application/json' } }
  let(:order_error) { CustomExceptions::Catalog::OrderError }
  let(:payment_error) { CustomExceptions::Catalog::PaymentError }

  describe 'orders moved with wrong values or out of order' do
    it 'refuses payments the order cannot take and keeps it untouched' do
      expect { service.add_payment(payment_method: 'pix', amount: '2000.01') }.to raise_error(order_error, /more than the R\$ 2.000,00 left/)
      expect { service.add_payment(payment_method: 'pix', amount: '-10') }.to raise_error(ActiveRecord::RecordInvalid)
      expect { service.add_payment(payment_method: 'pix', amount: '0') }.to raise_error(ActiveRecord::RecordInvalid)
      expect { service.add_payment(payment_method: 'bitcoin', amount: '10') }.to raise_error(ActiveRecord::RecordInvalid)
      # Change only exists in cash, and never short of the amount.
      expect { service.add_payment(payment_method: 'pix', amount: '100', tendered_amount: '150') }.to raise_error(ActiveRecord::RecordInvalid)
      expect { service.add_payment(payment_method: 'cash', amount: '100', tendered_amount: '50') }.to raise_error(ActiveRecord::RecordInvalid)

      expect(order.reload).to have_attributes(paid_amount: 0, payment_status: 'pending')
      expect(order.payments).to be_empty
      expect(order.history.pluck('event')).not_to include('payment')
    end

    it 'takes and gives back the stock once, whatever the repeated or skipped steps' do
      variant = sofa.default_variant
      service.confirm
      expect { service.confirm }.to raise_error(order_error, 'Only open orders can be confirmed')
      expect(variant.reload.stock_quantity).to eq(4)

      # The order has no delivery address: it is picked up, never shipped.
      expect { service.advance('shipped') }.to raise_error(order_error, 'This step does not apply to the order now')
      expect { service.advance('teleported') }.to raise_error(order_error, 'This step does not apply to the order now')

      service.cancel('Customer gave up')
      expect { service.cancel('again') }.to raise_error(order_error, 'Delivered or cancelled orders cannot be cancelled')
      expect { service.confirm }.to raise_error(order_error, 'Only open orders can be confirmed')
      expect { service.advance('ready') }.to raise_error(order_error, 'This step does not apply to the order now')
      expect(variant.reload.stock_quantity).to eq(5)
    end

    it 'refuses to cancel what the customer already took' do
      service.confirm
      service.advance('picked_up')

      expect { service.cancel('too late') }.to raise_error(order_error, 'Delivered or cancelled orders cannot be cancelled')
      expect(sofa.default_variant.reload.stock_quantity).to eq(4)
    end

    it 'keeps the discount under what is unpaid and locks it once the order is confirmed' do
      service.add_payment(payment_method: 'pix', amount: '1500')

      expect { service.update_details(discount: '600') }.to raise_error(order_error, /below the R\$ 1.500,00 already paid/)
      # A refused change is not saved; each request reads the order again.
      order.reload
      service.update_details(discount: '500')
      expect(order.reload).to have_attributes(total: 1500, payment_status: 'paid')

      service.confirm
      expect { service.update_details(discount: '0') }.to raise_error(order_error, 'The discount only changes while the order is open')
      service.update_details(notes: 'Leave with the doorman')
      expect(order.reload).to have_attributes(discount: 500, notes: 'Leave with the doorman')
    end

    it 'refuses a negative discount or one above the items' do
      expect { service.update_details(discount: '-5') }.to raise_error(ActiveRecord::RecordInvalid)
      order.reload
      expect { service.update_details(discount: '2000.01') }.to raise_error(ActiveRecord::RecordInvalid)
      expect(order.reload.total).to eq(2000)
    end

    it 'charges the sum of the rounded lines when weights leave fractions of a cent' do
      cart_service = Catalog::CartService.new(conversation: conversation, added_by: 'agent')
      3.times do |index|
        cheese = account.catalog_products.create!(name: "Cheese #{index}", sale_method: 'weight', unit: 'KG',
                                                  variants_attributes: [{ sku: "CHEESE#{index}", price: 9.99, stock_quantity: 50 }])
        cart_service.add_item(variant: cheese.default_variant, quantity: '1.5')
      end

      expect(cart_service.cart.items.map(&:total)).to all(eq(14.99))
      expect(cart_service.summary_text).to include('R$ 44,97')
      weighed = Catalog::OrderCreationService.new(cart: cart_service.cart, source: 'agent', user: agent).perform
      expect(weighed.reload).to have_attributes(subtotal: 44.97, total: 44.97)
      expect(weighed.items.sum(:total)).to eq(44.97)
    end

    it 'shows an open order paid in full as waiting for the team, not as payment in progress' do
      service.add_payment(payment_method: 'pix', amount: '500')
      expect(order.reload).to have_attributes(payment_status: 'partial', overall_status: 'awaiting_payment')

      service.add_payment(payment_method: 'pix', amount: '1500')
      expect(order.reload).to have_attributes(payment_status: 'paid', overall_status: 'open')
    end

    it 'counts an order discounted to zero as paid, with nothing left to charge' do
      service.update_details(discount: '2000')

      expect(order.reload).to have_attributes(total: 0, payment_status: 'paid', balance_due: 0)
      expect { service.add_payment(payment_method: 'cash', amount: '0.01') }.to raise_error(order_error, /more than the R\$ 0,00 left/)
    end

    it 'tells the customer, through Cosmos, the day the order was placed where the account is' do
      account.update!(reporting_timezone: 'America/Sao_Paulo')
      travel_to(Time.utc(2026, 12, 2, 1, 30)) { order }
      tool_context = Struct.new(:state).new({ conversation: { id: conversation.id } })

      orders = JSON.parse(Cosmos::Tools::ViewOrdersTool.new(create(:cosmos_assistant, account: account)).perform(tool_context))
      expect(orders.sole['placed_at']).to eq('2026-12-01')
    end

    it 'freezes the payments of a cancelled order' do
      payment = service.add_payment(payment_method: 'cash', amount: '500')
      service.cancel(nil)

      expect { service.remove_payment(payment) }.to raise_error(order_error, 'The order is cancelled')
      expect { service.add_payment(payment_method: 'pix', amount: '100') }.to raise_error(order_error, 'The order is cancelled')
      expect(order.reload.paid_amount).to eq(500)
    end
  end

  describe 'payment links when Mercado Pago misbehaves' do
    let(:checkout) { Catalog::CheckoutService.new(order: order, option_key: 'pix', sender: agent) }

    before { create(:integrations_hook, :mercado_pago, account: account) }

    it 'tells the agent why no link was made, and keeps none, when Mercado Pago fails or answers garbage' do
      stub_request(:post, 'https://api.mercadopago.com/v1/orders')
        .to_return(status: 500, body: { message: 'internal_error' }.to_json, headers: json).then
        .to_return(status: 201, body: { id: 'ORD01' }.to_json, headers: json).then
        .to_return(status: 201, body: '<html>maintenance</html>', headers: { 'Content-Type' => 'text/html' }).then
        .to_timeout.then
        .to_return(status: 401, body: { message: 'invalid_token' }.to_json, headers: json)

      expect { checkout.perform }.to raise_error(payment_error, 'Mercado Pago did not create the payment link: internal_error')
      expect { checkout.perform }.to raise_error(payment_error, /did not create the payment link: no checkout_url/)
      expect { checkout.perform }.to raise_error(payment_error, /did not create the payment link: no checkout_url/)
      expect { checkout.perform }.to raise_error(payment_error, /did not create the payment link/)
      expect { checkout.perform }.to raise_error(payment_error, /refused the access token/)

      expect(order.reload.checkout).to be_blank
      expect(conversation.messages.outgoing).to be_empty
    end

    it 'refuses options that are off, unknown or not paid online' do
      %w[boleto on_delivery].each do |option_key|
        expect { Catalog::CheckoutService.new(order: order, option_key: option_key, sender: agent).perform }
          .to raise_error(payment_error, 'This payment option is off, or Mercado Pago is not connected')
      end
    end

    it 'refuses a link for an order paid in full or cancelled' do
      service.add_payment(payment_method: 'cash', amount: '2000')
      expect { checkout.perform }.to raise_error(payment_error, 'The order has nothing left to pay')

      service.remove_payment(order.payments.sole)
      service.cancel(nil)
      expect { checkout.perform }.to raise_error(order_error, 'The order is cancelled')
    end

    it 'makes no second link while the customer is paying the first one' do
      order.update!(checkout: { 'mp_order_id' => 'OLD', 'amount' => '2000.0', 'url' => 'https://mp.test/old' })
      stub_request(:get, 'https://api.mercadopago.com/v1/orders/OLD').to_return(status: 200, body: { status: 'processing' }.to_json, headers: json)
      create_order = stub_request(:post, 'https://api.mercadopago.com/v1/orders')

      expect { checkout.perform }.to raise_error(payment_error, /already paid the previous payment link/)
      expect(create_order).not_to have_been_requested
    end

    it 'makes a link for what is left once the paid link is on the order' do
      paid_link = { id: 'OLD', status: 'processed', external_reference: "starchats-order-#{order.id}",
                    transactions: { payments: [{ id: 'PAY01', status: 'processed', amount: '1900.00', payment_method: { type: 'bank_transfer' } }] } }
      stub_request(:get, 'https://api.mercadopago.com/v1/orders/OLD').to_return(status: 200, body: paid_link.to_json, headers: json)
      service.update_details(discount: '100')
      order.update!(checkout: { 'mp_order_id' => 'OLD', 'amount' => '1900.0', 'url' => 'https://mp.test/old' })
      Catalog::MercadoPagoPaymentJob.perform_now(account.id, 'OLD')
      # The discount is taken back: R$ 100 is owed again.
      Catalog::OrderService.new(order: order.reload, user: agent).update_details(discount: '0')
      stub_request(:post, 'https://api.mercadopago.com/v1/orders')
        .to_return(status: 201, body: { id: 'NEW', checkout_url: 'https://mp.test/new' }.to_json, headers: json)

      expect(Catalog::CheckoutService.new(order: order.reload, option_key: 'pix', sender: agent).perform).to eq('https://mp.test/new')
      expect(order.reload.checkout).to include('mp_order_id' => 'NEW', 'amount' => '100.0')
    end

    it 'shows no link at all when the new one fails after the old one was cancelled' do
      order.update!(checkout: { 'mp_order_id' => 'OLD', 'amount' => '2000.0', 'url' => 'https://mp.test/old' })
      stub_request(:get, 'https://api.mercadopago.com/v1/orders/OLD').to_return(status: 200, body: { status: 'action_required' }.to_json, headers: json)
      stub_request(:post, 'https://api.mercadopago.com/v1/orders/OLD/cancel').to_return(status: 200, body: { status: 'canceled' }.to_json, headers: json)
      stub_request(:post, 'https://api.mercadopago.com/v1/orders').to_return(status: 500, body: { message: 'internal_error' }.to_json, headers: json)

      expect { checkout.perform }.to raise_error(payment_error, /internal_error/)
      expect(order.reload.current_checkout).to be_nil
    end

    it 'never offers again a link that was paid, even once a refund brings the balance back to its amount' do
      payment = { id: 'PAY01', status: 'processed', amount: '2000.00', payment_method: { type: 'bank_transfer' } }
      paid_link = { id: 'OLD', status: 'processed', external_reference: "starchats-order-#{order.id}", transactions: { payments: [payment] } }
      stub_request(:get, 'https://api.mercadopago.com/v1/orders/OLD').to_return { { status: 200, body: paid_link.to_json, headers: json } }
      order.update!(checkout: { 'mp_order_id' => 'OLD', 'amount' => '2000.0', 'url' => 'https://mp.test/old' })

      Catalog::MercadoPagoPaymentJob.perform_now(account.id, 'OLD')
      payment[:status] = 'refunded'
      paid_link[:status] = 'refunded'
      Catalog::MercadoPagoPaymentJob.perform_now(account.id, 'OLD')

      expect(order.reload).to have_attributes(paid_amount: 0, balance_due: 2000, current_checkout: nil)
    end

    it 'never offers again a link it cancelled because the order changed, once the order goes back to its amount' do
      order.update!(checkout: { 'mp_order_id' => 'OLD', 'amount' => '2000.0', 'url' => 'https://mp.test/old' })
      stub_request(:get, 'https://api.mercadopago.com/v1/orders/OLD').to_return(status: 200, body: { status: 'action_required' }.to_json, headers: json)
      cancel = stub_request(:post, 'https://api.mercadopago.com/v1/orders/OLD/cancel').to_return(status: 200, body: { status: 'canceled' }.to_json,
                                                                                                 headers: json)

      perform_enqueued_jobs(only: Catalog::MercadoPagoCheckoutCloseJob) { service.update_details(discount: '100') }
      order.reload
      service.update_details(discount: '0')

      expect(cancel).to have_been_requested
      expect(order.reload).to have_attributes(balance_due: 2000, current_checkout: nil)
    end

    it 'makes no new link when Mercado Pago refuses to cancel the old one, as the customer paid it meanwhile' do
      order.update!(checkout: { 'mp_order_id' => 'OLD', 'amount' => '2000.0', 'url' => 'https://mp.test/old' })
      stub_request(:get, 'https://api.mercadopago.com/v1/orders/OLD').to_return(status: 200, body: { status: 'action_required' }.to_json, headers: json)
      stub_request(:post, 'https://api.mercadopago.com/v1/orders/OLD/cancel')
        .to_return(status: 409, body: { errors: [{ code: 'cannot_cancel_order', message: 'cannot_cancel_order' }] }.to_json, headers: json)
      create_order = stub_request(:post, 'https://api.mercadopago.com/v1/orders')

      expect { checkout.perform }.to raise_error(payment_error, 'Mercado Pago did not create the payment link: cannot_cancel_order')
      expect(create_order).not_to have_been_requested
      expect(order.reload.checkout['mp_order_id']).to eq('OLD')
    end
  end

  describe 'freight chosen by a WhatsApp list title cut to its limit' do
    let(:flow) { Catalog::SalesFlowService.new(conversation: conversation, sender: agent) }

    before do
      Catalog::CartService.new(conversation: conversation, added_by: 'agent').add_item(variant: sofa.default_variant)
      flow.cart.update!(checkout_step: 'freight', freight_options: [
                          { 'table_id' => 1, 'name' => 'Transportadora Jamef - Expresso', 'value' => '90.0', 'lead_days' => 2 },
                          { 'table_id' => 2, 'name' => 'Transportadora Jamef - Economico', 'value' => '40.0', 'lead_days' => 7 },
                          { 'table_id' => 3, 'name' => 'Retirada na loja do centro', 'value' => '0.0', 'lead_days' => 0 }
                        ])
    end

    it 'refuses a cut title two options share, instead of charging the first one' do
      expect { flow.choose_freight('Transportadora Jamef ...') }.to raise_error(CustomExceptions::Catalog::CartError, /is not one of the options/)
      expect(flow.cart.reload.freight).to be_blank
    end

    it 'takes a cut title only one option has' do
      flow.choose_freight('Retirada na loja do c...')

      expect(flow.cart.reload.freight).to include('name' => 'Retirada na loja do centro')
    end
  end

  describe 'Mercado Pago notifications that do not match the order' do
    let(:payment) do
      { id: 'PAY01', status: 'processed', status_detail: 'accredited', amount: '2000.00', paid_amount: '2000.00',
        payment_method: { id: 'pix', type: 'bank_transfer' } }
    end
    let(:mp_order) { { id: 'ORD01', status: 'processed', external_reference: "starchats-order-#{order.id}", transactions: { payments: [payment] } } }
    let!(:mp_api) do
      stub_request(:get, 'https://api.mercadopago.com/v1/orders/ORD01')
        .to_return { { status: 200, body: mp_order.to_json, headers: json } }
    end
    let(:notes) { conversation.messages.where(private: true) }

    before { create(:integrations_hook, :mercado_pago, account: account) }

    def notify
      Catalog::MercadoPagoPaymentJob.perform_now(account.id, 'ORD01')
    end

    it "leaves alone an order of another account, a forged reference and an order that doesn't exist" do
      other_account = create(:account)
      other_order = other_account.catalog_orders.create!(number: 1, source: 'agent', subtotal: 2000)
      ["starchats-order-#{other_order.id}", "starchats-order-#{order.id}'; DROP TABLE catalog_orders;--", 'starchats-order-0', nil].each do |reference|
        mp_order[:external_reference] = reference
        notify
      end

      expect(order.reload.paid_amount).to eq(0)
      expect(other_order.reload.paid_amount).to eq(0)
    end

    it 'hands the conversation to the team, without failing, when the payment is more than the balance' do
      service.add_payment(payment_method: 'cash', amount: '500')

      expect { notify }.not_to raise_error
      expect(order.reload.paid_amount).to eq(500)
      expect(notes.last.content).to include('PAY01', 'was not updated', 'more than the R$ 1.500,00 left to pay')
      expect(conversation.reload.status).to eq('open')
      expect(conversation.messages.outgoing.where(private: false)).to be_empty
    end

    it 'hands the conversation to the team when a cancelled order gets paid' do
      service.cancel('Out of stock')

      notify

      expect(order.reload.paid_amount).to eq(0)
      expect(notes.last.content).to include('was not updated: The order is cancelled')
    end

    it 'gives the team the reason in the account language' do
      account.update!(locale: 'pt_BR')
      # Production falls back to English for a key Crowdin has not translated yet; the test environment does not.
      allow(I18n).to receive(:t).and_call_original
      allow(I18n).to receive(:t).with('catalog.checkout.activity.not_settled', any_args) { |_key, **args| "not settled: #{args[:reason]}" }
      service.add_payment(payment_method: 'cash', amount: '500')

      notify

      expect(notes.last.content).to include('O valor passa dos R$ 1.500,00 que faltam pagar')
    end

    it 'fails loudly when Mercado Pago is down, so the job retries, and changes nothing' do
      stub_request(:get, 'https://api.mercadopago.com/v1/orders/ORD01').to_return(status: 503, body: { message: 'unavailable' }.to_json, headers: json)

      expect { notify }.to raise_error(Catalog::MercadoPagoClient::Error, 'unavailable')
      expect(order.reload.paid_amount).to eq(0)
    end

    it 'asks Mercado Pago nothing once the integration was removed' do
      account.hooks.destroy_all

      notify

      expect(mp_api).not_to have_been_requested
    end

    it 'registers a payment type it does not know as other' do
      payment[:payment_method] = { id: 'crypto', type: 'crypto_wallet' }

      notify

      expect(order.payments.sole).to have_attributes(payment_method: 'other', amount: 2000)
    end

    it 'never takes off more than was registered when refunds add up past the payment' do
      notify
      payment[:status_detail] = 'partially_refunded'
      mp_order[:transactions][:refunds] = [{ id: 'R1', transaction_id: 'PAY01', amount: '1500.00', status: 'processed' },
                                           { id: 'R2', transaction_id: 'PAY01', amount: '1000.00', status: 'processed' }]

      notify

      expect(order.reload.paid_amount).to eq(0)
      expect(order.payments).to be_empty
      expect(notes.last.content).to start_with('R$ 2.000,00 of Mercado Pago payment PAY01')
    end

    it 'takes nothing off a payment registered with the installment interest when nothing was refunded' do
      service.add_payment(payment_method: 'credit_card', amount: '2000', reference: 'Mercado Pago PAY01')
      payment.merge!(amount: '1900.00', paid_amount: '2000.00')

      notify

      expect(order.reload.paid_amount).to eq(2000)
      expect(notes).to be_empty
    end

    it 'ignores refunds that failed or belong to another payment' do
      notify
      mp_order[:transactions][:refunds] = [{ id: 'R1', transaction_id: 'PAY01', amount: '500.00', status: 'failed' },
                                           { id: 'R2', transaction_id: 'PAY99', amount: '500.00', status: 'processed' }]

      notify

      expect(order.reload.paid_amount).to eq(2000)
      expect(notes).to be_empty
    end
  end
end
