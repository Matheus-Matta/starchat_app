# Sends the customer a Mercado Pago Checkout Pro link to pay what is left of an order,
# with Pix or a credit card as they chose. On WhatsApp it goes as a link button; the
# payment comes back through the Mercado Pago order webhook (Catalog::MercadoPagoPaymentJob).
class Catalog::CheckoutService
  EXTERNAL_REFERENCE_PREFIX = 'starchats-order-'.freeze
  ORDER_REFERENCE_PATTERN = /\A#{EXTERNAL_REFERENCE_PREFIX}([1-9][0-9]*)\z/
  # Each option shows only its payment types on the checkout; Pix is a bank transfer there.
  EXCLUDED_PAYMENT_TYPES = {
    'pix' => %w[credit_card debit_card ticket atm prepaid_card],
    'credit_card' => %w[bank_transfer debit_card ticket atm prepaid_card]
  }.freeze

  pattr_initialize [:order!, :option_key!, :sender!]

  # Without send_message, the caller sends the link (Cosmos puts it in its own reply).
  def perform(send_message: true)
    option = Catalog::PaymentOptions.new(order.account).find_available(option_key)
    raise payment_error(:unavailable_option) unless option && Catalog::PaymentOptions::CHECKOUT_KEYS.include?(option_key)

    order.reload
    amount = payable_amount
    checkout = create_link(option, amount)
    url = checkout.fetch('checkout_url')

    order.with_lock do
      raise payment_error(:balance_changed) unless payable_amount == amount

      save_checkout(checkout, option, amount)
      deliver(option, url, amount) if send_message
    end
    url
  end

  def self.order_id_from(external_reference)
    match = ORDER_REFERENCE_PATTERN.match(external_reference.to_s)
    match[1].to_i if match
  end

  private

  def payable_amount
    raise CustomExceptions::Catalog::OrderError.new(reason: :cancelled) if order.status == 'cancelled'
    raise payment_error(:nothing_to_pay) unless order.balance_due.positive?

    order.balance_due
  end

  # The previous link is cancelled first, so the customer never holds two payable links; when
  # it was paid and its payment isn't on the order yet, it is on the way and no new link is made.
  # Once cancelled it is forgotten, so a failed new link doesn't leave it showing as payable.
  def create_link(option, amount)
    previous = order.checkout&.dig('mp_order_id')
    raise payment_error(:previous_link_paid) if previous && previous_payment_pending?(previous)

    order.update!(checkout: nil) if previous

    checkout = client.create_order(order_body(option, amount), idempotency_key: SecureRandom.uuid)
    url = checkout['checkout_url'] if checkout.is_a?(Hash)
    raise Catalog::MercadoPagoClient::Error.new('no checkout_url in the response', status: nil) unless url.is_a?(String) && url.present?

    checkout
  rescue Catalog::MercadoPagoClient::Error => e
    raise payment_error(e.unauthorized? ? :invalid_token : :checkout_failed, message: e.message)
  end

  def previous_payment_pending?(mp_order_id)
    return false unless Catalog::MercadoPagoClient::PAID_STATUSES.include?(client.close_order(mp_order_id))

    references = Array(client.order(mp_order_id).dig('transactions', 'payments')).map { |payment| "Mercado Pago #{payment['id']}" }
    !order.payments.exists?(reference: references)
  end

  def save_checkout(checkout, option, amount)
    order.update!(checkout: { 'provider' => 'mercado_pago', 'option' => option_key, 'mp_order_id' => checkout['id'],
                              'url' => checkout.fetch('checkout_url'), 'amount' => amount.to_s, 'created_at' => Time.current.iso8601 },
                  history: order.history + [{ 'event' => 'payment_link', 'user_name' => sender.try(:name), 'detail' => option[:label],
                                              'at' => Time.current.iso8601 }.compact])
  end

  # Checkout Pro on the Orders API: amounts go as strings, and the item total must match the order's.
  def order_body(option, balance)
    amount = format('%.2f', balance)
    title = I18n.with_locale(order.account.locale) { I18n.t('catalog.checkout.item_title', number: order.number) }
    {
      type: 'online', processing_mode: 'manual', total_amount: amount, description: title,
      external_reference: "#{EXTERNAL_REFERENCE_PREFIX}#{order.id}",
      items: [{ external_code: "order-#{order.id}", title: title, quantity: 1, unit_price: amount }],
      payer: payer,
      config: { payment_method: { not_allowed_types: EXCLUDED_PAYMENT_TYPES.fetch(option_key), max_installments: option[:max_installments] }.compact }
    }.compact
  end

  def payer
    document = order.customer_document
    { first_name: order.customer_name, email: order.contact&.email.presence,
      identification: document && { type: document.length == 14 ? 'CNPJ' : 'CPF', number: document } }.compact.presence
  end

  def deliver(option, url, amount)
    conversation = order.conversation
    return unless conversation

    content = I18n.with_locale(order.account.locale) do
      [I18n.t('catalog.checkout.message', number: order.number, total: Catalog.format_price(amount), option: option[:label]), url].join("\n")
    end
    conversation.messages.create!(
      message_type: :outgoing, account_id: order.account_id, inbox_id: conversation.inbox_id, sender: sender, content: content,
      content_attributes: { catalog_generated: true, cta_url: { url: url, display_text: I18n.with_locale(order.account.locale) { I18n.t('catalog.checkout.button') } } }
    )
  end

  def client
    @client ||= Catalog::MercadoPagoClient.for(order.account) || raise(payment_error(:unavailable_option))
  end

  def payment_error(reason, **details)
    CustomExceptions::Catalog::PaymentError.new(reason: reason, **details)
  end
end
