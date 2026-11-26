# Moves an order through its steps, as the Starrp sale: confirming takes the stock and a
# cancelled confirmed order gives it back. Each step is kept in the history with who did it.
class Catalog::OrderService
  # The fulfillment each step comes from. Shipping is for orders that deliver; an order
  # without delivery is picked up at the store.
  FULFILLMENT_STEPS = {
    'ready' => %w[pending], 'shipped' => %w[ready], 'delivered' => %w[shipped], 'picked_up' => %w[pending ready]
  }.freeze
  DELIVERY_STEPS = %w[shipped delivered].freeze
  STEP_TIMESTAMPS = { 'ready' => :ready_at, 'shipped' => :shipped_at, 'delivered' => :delivered_at, 'picked_up' => :delivered_at }.freeze

  # Without a user, the change came from Mercado Pago.
  pattr_initialize [:order!, { user: nil }]

  def confirm
    order.with_lock do
      raise order_error(:not_open) unless order.status == 'open'

      move_stock(-1)
      order.update!(status: 'confirmed', confirmed_at: Time.current, history: order.history + [event('confirmed')])
    end
  end

  def advance(step)
    order.with_lock do
      raise order_error(:invalid_step) unless step_allowed?(step)

      order.update!(:fulfillment_status => step, STEP_TIMESTAMPS.fetch(step) => Time.current, :history => order.history + [event(step)])
    end
  end

  # A payment can't go past what is left to pay; in cash the rest of what was handed over is change.
  def add_payment(payment_method:, amount:, tendered_amount: nil, reference: nil, receipt: nil)
    order.with_lock do
      raise order_error(:cancelled) if order.status == 'cancelled'
      raise order_error(:overpaid, balance: Catalog.format_price(order.balance_due)) if amount.to_d > order.balance_due

      payment = order.payments.create!(payment_method: payment_method, amount: amount, tendered_amount: tendered_amount.presence,
                                       reference: reference.presence, receipt: receipt.presence, created_by: user, paid_at: Time.current)
      order.update!(paid_amount: order.paid_amount + payment.amount, history: order.history + [event('payment', detail: payment_detail(payment))])
      payment
    end
  end

  def remove_payment(payment)
    order.with_lock do
      raise order_error(:cancelled) if order.status == 'cancelled'

      payment.reload.destroy!
      order.update!(paid_amount: order.paid_amount - payment.amount,
                    history: order.history + [event('payment_removed', detail: payment_detail(payment))])
    end
  end

  def add_attachment(file)
    order.attachments.attach(file)
    order.update!(history: order.history + [event('attachment', detail: file.original_filename)])
  end

  def remove_attachment(attachment)
    attachment.purge_later
    order.update!(history: order.history + [event('attachment_removed', detail: attachment.filename.to_s)])
  end

  # Discount changes the total, so it only changes while the order is open; notes always can.
  def update_details(attributes)
    order.with_lock do
      raise order_error(:locked) if attributes.key?(:discount) && order.status != 'open'

      order.assign_attributes(attributes)
      paid = order.paid_amount
      new_total = order.items_and_freight - order.discount.to_d
      raise order_error(:discount_exceeds_unpaid, paid: Catalog.format_price(paid)) if order.discount_changed? && paid.positive? && new_total < paid

      order.save!
    end
  end

  def cancel(reason)
    order.with_lock do
      raise order_error(:not_cancellable) if order.status == 'cancelled' || %w[delivered picked_up].include?(order.fulfillment_status)

      move_stock(1) if order.confirmed_at
      order.update!(status: 'cancelled', cancelled_at: Time.current, cancel_reason: reason.presence,
                    history: order.history + [event('cancelled', detail: reason.presence)])
    end
  end

  private

  def step_allowed?(step)
    return false unless order.status == 'confirmed' && FULFILLMENT_STEPS.fetch(step, []).include?(order.fulfillment_status)
    return !order.delivers? if step == 'picked_up'

    DELIVERY_STEPS.exclude?(step) || order.delivers?
  end

  # Kits take stock from their components and services hold none, as the cart counts it.
  def move_stock(direction)
    order.items.includes(variant: { product: { kit_components: :variant } }).each do |item|
      product = item.variant&.product
      next unless product

      if product.keeps_stock?
        adjust_stock(item.variant, direction * item.quantity)
      elsif product.kit? && product.track_stock
        product.kit_components.each { |component| adjust_stock(component.variant, direction * item.quantity * component.quantity) }
      end
    end
  end

  def adjust_stock(variant, quantity)
    variant.with_lock { variant.update!(stock_quantity: variant.stock_quantity + quantity) }
  end

  def payment_detail(payment)
    "#{I18n.t("catalog.payment_methods.#{payment.payment_method}")} · #{Catalog.format_price(payment.amount)}"
  end

  def event(name, detail: nil)
    { 'event' => name, 'user_name' => user&.name, 'source' => ('mercado_pago' unless user), 'detail' => detail,
      'at' => Time.current.iso8601 }.compact
  end

  def order_error(reason, **details)
    CustomExceptions::Catalog::OrderError.new(reason: reason, **details)
  end
end
