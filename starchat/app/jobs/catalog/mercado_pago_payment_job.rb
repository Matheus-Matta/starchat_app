# Keeps each Mercado Pago payment of an order on its catalog order at what the seller kept:
# an approved payment is registered once and the customer thanked, and a refund (partial or
# full) or a lost chargeback takes its amount off. Money the order can't reflect calls the team.
class Catalog::MercadoPagoPaymentJob < ApplicationJob
  queue_as :default

  PAYMENT_METHODS = { 'credit_card' => 'credit_card', 'debit_card' => 'debit_card', 'bank_transfer' => 'pix', 'ticket' => 'bank_slip' }.freeze
  # A chargeback the seller won (reimbursed) leaves the money with them.
  REVERSED_STATUSES = %w[refunded charged_back].freeze

  def perform(account_id, mp_order_id)
    account = Account.find(account_id)
    client = Catalog::MercadoPagoClient.for(account)
    return unless client

    mp_order = client.order(mp_order_id)
    order = account.catalog_orders.find_by(id: Catalog::CheckoutService.order_id_from(mp_order['external_reference']))
    return unless order

    refunds = Array(mp_order.dig('transactions', 'refunds')).select { |refund| refund['status'] == 'processed' }
    payments = Array(mp_order.dig('transactions', 'payments'))
    payments.each { |payment| settle(order, payment, kept_amount(payment, refunds)) }
    forget_paid_link(order, mp_order_id, payments)
  end

  private

  # What the seller keeps of a payment: what was paid less its processed refunds.
  def kept_amount(payment, refunds)
    return 0.to_d if REVERSED_STATUSES.include?(payment['status']) && payment['status_detail'] != 'reimbursed'

    # `amount` is what the order charged; `paid_amount` can add the installment interest the buyer paid Mercado Pago.
    paid = (payment['amount'] || payment['paid_amount']).to_d
    refunded = refunds.select { |refund| refund['transaction_id'] == payment['id'] }.sum { |refund| refund['amount'].to_d }
    [paid - refunded, 0.to_d].max
  end

  def settle(order, payment, kept)
    paid = order.with_lock do
      registered = order.payments.find_by(reference: reference(payment))
      if registered
        # Below what was charged too: a payment registered before `amount` was used can hold the installment interest.
        reduce(order, payment, registered, kept) if kept < [registered.amount, (payment['amount'] || payment['paid_amount']).to_d].min
        next
      end
      # A chargeback the seller won gives back a payment it had taken off; the customer paid long ago.
      won_back = payment['status'] == 'charged_back'
      next unless kept.positive? && (payment['status'] == 'processed' || won_back)

      register(order, payment, kept, notify: !won_back)
      kept
    end
    # The activity job only runs once the payment is committed.
    activity(order, translate(order, 'paid', number: order.number, amount: Catalog.format_price(paid))) if paid
  rescue CustomExceptions::Catalog::OrderError => e
    reason = I18n.with_locale(order.account.locale) { e.message }
    call_team(order, translate(order, 'not_settled', id: payment['id'], number: order.number, reason: reason))
  end

  # A link whose payment is on the order is spent: it no longer stands for what the order owes, even
  # once a refund brings the balance back to its amount.
  def forget_paid_link(order, mp_order_id, payments)
    order.with_lock do
      next unless order.checkout&.dig('mp_order_id') == mp_order_id
      next unless order.payments.exists?(reference: payments.map { |payment| reference(payment) })

      order.update!(checkout: nil)
    end
  end

  def register(order, payment, amount, notify:)
    Catalog::OrderService.new(order: order).add_payment(payment_method: payment_method(payment), amount: amount.to_s, reference: reference(payment))
    notify_customer(order, amount) if notify
  end

  # The registered payment is replaced by what is left of it. A cancelled order refunded in
  # Mercado Pago is the usual way back: nothing to settle.
  def reduce(order, payment, registered, kept)
    return if order.status == 'cancelled'

    service = Catalog::OrderService.new(order: order)
    service.remove_payment(registered)
    service.add_payment(payment_method: registered.payment_method, amount: kept.to_s, reference: registered.reference) if kept.positive?
    call_team(order, translate(order, 'reversed', id: payment['id'], number: order.number, amount: Catalog.format_price(registered.amount - kept)))
  end

  def payment_method(payment)
    PAYMENT_METHODS.fetch(payment.dig('payment_method', 'type'), 'other')
  end

  def reference(payment)
    "Mercado Pago #{payment['id']}"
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

  # Money the order doesn't reflect needs a person: the note goes in the conversation, which
  # Cosmos hands to the team, or reopens when it was resolved.
  def call_team(order, content)
    conversation = order.conversation
    return unless conversation

    conversation.messages.create!(message_type: :outgoing, private: true, account_id: order.account_id, inbox_id: conversation.inbox_id,
                                  content: content)
    conversation.pending? ? conversation.bot_handoff! : conversation.open!
  end

  def activity(order, content)
    return unless order.conversation

    ::Conversations::ActivityMessageJob.perform_later(order.conversation, account_id: order.account_id, inbox_id: order.conversation.inbox_id,
                                                                          message_type: :activity, content: content)
  end

  def translate(order, key, **)
    I18n.with_locale(order.account.locale) { I18n.t("catalog.checkout.activity.#{key}", **) }
  end
end
