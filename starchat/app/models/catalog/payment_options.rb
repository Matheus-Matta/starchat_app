# How a customer can pay for what they order in a conversation, as Cosmos offers it: Pix and
# credit card through the Mercado Pago checkout, or paying on delivery. The account turns
# each one on and names its button; Pix and card also need Mercado Pago connected, and without
# it Cosmos offers payment only when the account places orders without online payment.
class Catalog::PaymentOptions
  KEYS = %w[pix credit_card on_delivery].freeze
  CHECKOUT_KEYS = %w[pix credit_card].freeze
  # Without online payment, the account may let the customer place the order and arrange the payment with a seller.
  ARRANGE_KEY = 'arrange'.freeze
  # What the cart records for each option.
  CART_ATTRIBUTES = {
    'pix' => { payment_method: 'pix', pay_on_delivery: false },
    'credit_card' => { payment_method: 'credit_card', pay_on_delivery: false },
    'on_delivery' => { payment_method: nil, pay_on_delivery: true }
  }.freeze
  # How the customer may pay the courier or at the store, when paying on delivery.
  DELIVERY_METHODS = %w[cash pix credit_card debit_card voucher].freeze
  DELIVERY_METHODS_OFF_BY_DEFAULT = %w[voucher].freeze
  # A WhatsApp reply button holds at most 20 characters.
  LABEL_LIMIT = 20
  INSTALLMENTS_RANGE = (1..12)

  pattr_initialize :account

  def all
    KEYS.map do |key|
      saved = settings.fetch(key, {})
      enabled = saved.fetch('enabled', true)
      option = { key: key, label: saved['label'].presence || label_for(key), enabled: enabled,
                 requires_checkout: CHECKOUT_KEYS.include?(key), available: enabled && (CHECKOUT_KEYS.exclude?(key) || checkout_active?) }
      case key
      when 'credit_card' then option.merge(max_installments: saved.fetch('max_installments', INSTALLMENTS_RANGE.max))
      when 'on_delivery' then option.merge(methods: delivery_methods_from(saved.fetch('methods', {})))
      else option
      end
    end
  end

  # The ways to pay on delivery the account takes now.
  def delivery_methods
    delivery_methods_from(settings.dig('on_delivery', 'methods') || {}).select { |method| method[:enabled] }
  end

  def available
    all.select { |option| option[:available] }
  end

  # The buttons the sale's payment step sends. With online payment, every available option; without it, the
  # account either places orders anyway (paying on delivery, when on, or arranging with a seller) or offers
  # none, and a seller takes the sale.
  def offered
    return available if checkout_active? && available.any?
    return [] unless account.catalog_place_order_without_payment

    available.reject { |option| option[:requires_checkout] } +
      [{ key: ARRANGE_KEY, label: label_for(ARRANGE_KEY), enabled: true, requires_checkout: false, available: true }]
  end

  # The customer sees the button, so it follows the account language, not the agent's.
  def label_for(key)
    I18n.with_locale(account.locale) { I18n.t("catalog.payment_options.#{key}") }
  end

  def find_available(key)
    available.find { |option| option[:key] == key }
  end

  def checkout_active?
    return @checkout_active if defined?(@checkout_active)

    @checkout_active = Catalog::MercadoPagoClient.for(account).present?
  end

  # options: { 'pix' => { 'enabled' => true, 'label' => 'Pix' }, ... }
  def update(options)
    updated = KEYS.index_with do |key|
      option = options.fetch(key, {})
      label = option['label'].to_s.strip
      raise payment_error(:label_too_long, limit: LABEL_LIMIT) if label.length > LABEL_LIMIT

      { 'enabled' => ActiveModel::Type::Boolean.new.cast(option.fetch('enabled', true)), 'label' => label.presence,
        'max_installments' => (installments(option['max_installments']) if key == 'credit_card'),
        'methods' => (delivery_method_settings(option['methods']) if key == 'on_delivery') }.compact
    end
    account.update!(catalog_payment_options: updated)
  end

  private

  def delivery_methods_from(saved)
    DELIVERY_METHODS.map do |method|
      { key: method, label: I18n.with_locale(account.locale) { I18n.t("catalog.payment_methods.#{method}") },
        enabled: saved.fetch(method, DELIVERY_METHODS_OFF_BY_DEFAULT.exclude?(method)) }
    end
  end

  def delivery_method_settings(methods)
    DELIVERY_METHODS.index_with do |method|
      value = methods.to_h[method]
      value.nil? ? DELIVERY_METHODS_OFF_BY_DEFAULT.exclude?(method) : ActiveModel::Type::Boolean.new.cast(value)
    end
  end

  def settings
    account.catalog_payment_options || {}
  end

  def installments(value)
    return INSTALLMENTS_RANGE.max if value.blank?

    value.to_i.clamp(INSTALLMENTS_RANGE.min, INSTALLMENTS_RANGE.max)
  end

  def payment_error(reason, **details)
    CustomExceptions::Catalog::PaymentError.new(reason: reason, **details)
  end
end
