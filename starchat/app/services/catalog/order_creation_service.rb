# Closes the open cart of a conversation as an order, as a Starrp sale is closed: the
# items, the customer document, the billing address, the chosen freight and how the
# customer will pay are copied.
# The order delivers when a freight was chosen; without one the customer picks it up.
class Catalog::OrderCreationService
  # pg_advisory_xact_lock(namespace, account_id): numbers are sequential per account.
  NUMBER_LOCK_NAMESPACE = 7301

  pattr_initialize [:cart!, :source!, { user: nil }]

  def perform
    order = Catalog::Order.transaction do
      # Two requests closing the same cart at once: the second finds it closed.
      cart.lock!
      raise CustomExceptions::Catalog::OrderError.new(reason: :cart_closed) unless cart.status == 'open'
      raise CustomExceptions::Catalog::OrderError.new(reason: :empty_cart) if cart.items.empty?

      cart.account.catalog_orders.create!(order_attributes.merge(discount_attributes)).tap do |created|
        copy_items(created)
        cart.update!(status: 'closed')
      end
    end
    post_activity(order)
    order
  end

  private

  def order_attributes
    conversation = cart.conversation
    {
      number: next_number, conversation: conversation, contact: cart.contact, inbox: cart.inbox, cart: cart, source: source,
      created_by: user, seller: user || conversation.assignee, customer_name: cart.contact&.name,
      customer_phone: cart.contact&.phone_number, customer_email: cart.contact&.email,
      customer_document: cart.customer_document, customer_ordered_at: cart.customer_ordered_at,
      delivery_address: (cart.delivery_address if cart.freight), billing_address: cart.billing_address || cart.delivery_address,
      freight: cart.freight, freight_value: cart.freight_value, subtotal: cart.items_total,
      payment_method: cart.payment_method, pay_on_delivery: cart.pay_on_delivery, change_for: cart.change_for,
      history: [{ 'event' => 'created', 'user_name' => user&.name, 'source' => source, 'at' => Time.current.iso8601 }.compact]
    }
  end

  # The coupon is checked again locked, so two orders at once can't pass its usage limit; a
  # coupon that no longer holds stops the order with why.
  def discount_attributes
    coupon = cart.coupon
    coupon_discount = 0
    if coupon
      coupon.lock!
      coupon_discount = Catalog::CouponService.new(coupon: coupon, cart: cart).discount
    end
    discount = [coupon_discount + cart.payment_discount, cart.items_total + cart.freight_value].min
    { coupon: coupon, coupon_code: coupon&.code, discount: discount }
  end

  def next_number
    Catalog::Order.connection.execute("SELECT pg_advisory_xact_lock(#{NUMBER_LOCK_NAMESPACE}, #{cart.account_id.to_i})")
    cart.account.catalog_orders.maximum(:number).to_i + 1
  end

  # Cart items are ordered by id, so a parent is always copied before what hangs from it.
  def copy_items(order)
    copies = {}
    cart.items.includes(variant: :product).each_with_index do |item, index|
      copies[item.id] = order.items.create!(
        variant: item.variant, parent_item: copies[item.parent_item_id], position: index, kind: item.kind, sku: item.sku,
        name: item.name, unit: item.variant&.product&.unit, quantity: item.quantity, unit_price: item.unit_price
      )
    end
  end

  def post_activity(order)
    content = I18n.with_locale(order.account.locale) do
      I18n.t('catalog.order.activity.created', number: order.number, total: Catalog.format_price(order.total))
    end
    ::Conversations::ActivityMessageJob.perform_later(
      order.conversation, account_id: order.account_id, inbox_id: order.conversation.inbox_id, message_type: :activity, content: content
    )
  end
end
