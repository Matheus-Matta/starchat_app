# Registers the accredited payments of a Mercado Pago order on its catalog order, each once,
# and tells the customer.
class Catalog::MercadoPagoPaymentJob < ApplicationJob
  queue_as :default

  PAYMENT_METHODS = { 'credit_card' => 'credit_card', 'debit_card' => 'debit_card', 'bank_transfer' => 'pix', 'ticket' => 'bank_slip' }.freeze

  def perform(account_id, mp_order_id)
    account = Account.find(account_id)
    client = Catalog::MercadoPagoClient.for(account)
    return unless client

    mp_order = client.order(mp_order_id)
    order = account.catalog_orders.find_by(id: Catalog::CheckoutService.order_id_from(mp_order['external_reference']))
    return unless order

    Array(mp_order.dig('transactions', 'payments')).each do |payment|
      register(order, payment) if payment['status_detail'] == 'accredited'
    end
  end

  private

  def register(order, payment)
    reference = "Mercado Pago #{payment['id']}"
    amount = (payment['paid_amount'] || payment['amount']).to_d
    registered = order.with_lock do
      next false if order.payments.exists?(reference: reference)

      Catalog::OrderService.new(order: order).add_payment(
        payment_method: PAYMENT_METHODS.fetch(payment.dig('payment_method', 'type'), 'other'), amount: amount.to_s, reference: reference
      )
      notify_customer(order, amount)
      true
    end
    return unless registered

    I18n.with_locale(order.account.locale) do
      activity(order, I18n.t('catalog.checkout.activity.paid', number: order.number, amount: Catalog.format_price(amount)))
    end
  rescue CustomExceptions::Catalog::OrderError => e
    activity(order, I18n.t('catalog.checkout.activity.not_registered', id: payment['id'], number: order.number, reason: e.message))
  end

  def notify_customer(order, amount)
    conversation = order.conversation
    return unless conversation

    I18n.with_locale(order.account.locale) do
      amount = Catalog.format_price(amount)
      conversation.messages.create!(message_type: :outgoing, account_id: order.account_id, inbox_id: conversation.inbox_id,
                                    content: I18n.t('catalog.checkout.paid_message', number: order.number, amount: amount))
    end
  end

  def activity(order, content)
    return unless order.conversation

    ::Conversations::ActivityMessageJob.perform_later(order.conversation, account_id: order.account_id, inbox_id: order.conversation.inbox_id,
                                                                          message_type: :activity, content: content)
  end
end
