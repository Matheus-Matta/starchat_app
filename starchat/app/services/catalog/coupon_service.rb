# Whether a coupon holds for a cart as it is now, and what it takes off.
#
#   Catalog::CouponService.new(coupon: coupon, cart: cart).discount  # => 25.0, or raises why it doesn't hold
#
# Period, weekdays and hours are read in the account's reporting time zone (or the cart's
# inbox one): "22:00 to 06:00" on Fridays still holds at 02:00 on Saturday. The limits of
# subtotal and quantity count the whole cart; the discount falls only on the eligible items.
class Catalog::CouponService
  pattr_initialize [:coupon!, :cart!]

  def discount
    check!
    return cart.freight_value if coupon.free_shipping?

    base = eligible_items.sum(&:total)
    coupon.discount_type == 'percentage' ? (base * coupon.value / 100).round(2) : [coupon.value, base].min
  end

  def check!
    check_period!
    check_usage!
    check_cart_limits!
    raise error(:coupon_no_eligible_items) if eligible_items.empty?
  end

  def eligible_items
    @eligible_items ||= cart.items.includes(variant: :product).select { |item| eligible?(item) }
  end

  private

  def check_period!
    raise error(:coupon_inactive) unless coupon.active

    now = Time.current
    raise error(:coupon_not_started, date: I18n.l(coupon.starts_at.in_time_zone(time_zone), format: :short)) if coupon.starts_at&.>(now)
    raise error(:coupon_expired) if coupon.ends_at && now >= coupon.ends_at
    raise error(:coupon_off_schedule) unless on_schedule?(now.in_time_zone(time_zone))
  end

  def check_usage!
    customer_uses = coupon.uses.where(contact_id: cart.contact_id)
    raise error(:coupon_usage_limit) if coupon.usage_limit && coupon.uses.count >= coupon.usage_limit
    raise error(:coupon_customer_limit) if coupon.usage_limit_per_customer && customer_uses.count >= coupon.usage_limit_per_customer
    raise error(:coupon_first_order_only) if coupon.first_order_only && customer_orders.exists?
  end

  def customer_orders
    cart.account.catalog_orders.where(contact_id: cart.contact_id).where.not(status: 'cancelled')
  end

  def check_cart_limits!
    subtotal = cart.items_total
    quantity = cart.items.sum(&:quantity)
    raise error(:coupon_min_subtotal, value: Catalog.format_price(coupon.min_subtotal)) if coupon.min_subtotal&.>(subtotal)
    raise error(:coupon_max_subtotal, value: Catalog.format_price(coupon.max_subtotal)) if coupon.max_subtotal&.<(subtotal)
    raise error(:coupon_min_quantity, value: format_quantity(coupon.min_quantity)) if coupon.min_quantity&.>(quantity)
    raise error(:coupon_max_quantity, value: format_quantity(coupon.max_quantity)) if coupon.max_quantity&.<(quantity)
  end

  # A window that crosses midnight (22:00 to 06:00) belongs to the day it started.
  def on_schedule?(local)
    start_time = coupon.start_time
    end_time = coupon.end_time
    now = local.strftime('%H:%M')
    overnight = start_time && end_time && start_time > end_time
    day = overnight && now <= end_time ? (local.wday - 1) % 7 : local.wday
    return false if coupon.weekdays.any? && coupon.weekdays.exclude?(day)
    return now >= start_time || now <= end_time if overnight

    (start_time.nil? || now >= start_time) && (end_time.nil? || now <= end_time)
  end

  def eligible?(item)
    product = item.variant&.product
    return false unless product
    return false unless within_item_price?(item.unit_price)
    return false if coupon.exclude_promotional && item.variant.on_sale?
    return false if excluded_product_ids.include?(product.id) || excluded_category_ids.include?(product.category_id)

    case coupon.product_scope
    when 'products' then product_ids.include?(product.id)
    when 'categories' then category_ids.include?(product.category_id)
    else true
    end
  end

  def within_item_price?(price)
    (coupon.min_item_price.nil? || price >= coupon.min_item_price) && (coupon.max_item_price.nil? || price <= coupon.max_item_price)
  end

  def product_ids
    @product_ids ||= coupon.product_ids.to_set
  end

  def excluded_product_ids
    @excluded_product_ids ||= coupon.excluded_product_ids.to_set
  end

  # A category holds its subcategories.
  def category_ids
    @category_ids ||= Catalog::Category.with_descendant_ids(coupon.category_ids)
  end

  def excluded_category_ids
    @excluded_category_ids ||= Catalog::Category.with_descendant_ids(coupon.excluded_category_ids)
  end

  def time_zone
    cart.account.reporting_timezone.presence || cart.inbox&.timezone || 'UTC'
  end

  def format_quantity(value)
    ActiveSupport::NumberHelper.number_to_rounded(value, precision: 3, strip_insignificant_zeros: true)
  end

  def error(reason, **details)
    CustomExceptions::Catalog::CartError.new(reason: reason, **details)
  end
end
