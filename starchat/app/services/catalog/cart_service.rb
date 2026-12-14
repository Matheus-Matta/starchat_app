# Builds the open cart of a conversation. Items offered alongside a product keep the
# price and kind their rule gives them. Agents and Cosmos change the cart through here,
# so the limits below hold for both; Cosmos also can't sell beyond the stock.
class Catalog::CartService
  MAX_ITEMS = 50
  MAX_QUANTITY = 1000
  MAX_SUGGESTIONS = 3
  CONVERSATION_MESSAGES_FOR_RANKING = 20
  CONVERSATION_EMBEDDING_TTL = 1.hour

  pattr_initialize [:conversation!, :added_by!]

  def cart
    @cart ||= Catalog::Cart.open_for(conversation) || Catalog::Cart.create_or_find_by!(conversation: conversation, status: 'open') do |new_cart|
      new_cart.assign_attributes(account_id: conversation.account_id, contact: conversation.contact, inbox: conversation.inbox, source: added_by)
    end
  end

  def add_item(variant:, quantity: 1, parent_item: nil, replace_quantity: false)
    quantity = quantity.to_d
    raise cart_error(:invalid_quantity) unless quantity.positive? || replace_quantity

    mutate_items do |current_cart|
      parent_item = cart_item!(current_cart, parent_item) if parent_item
      existing = current_cart.items.find { |item| item.variant_id == variant.id && item.parent_item_id == parent_item&.id }
      raise cart_error(:invalid_quantity) unless quantity.positive? || existing

      if existing
        change_quantity(existing, replace_quantity ? quantity : existing.quantity + quantity)
        next existing
      end

      raise cart_error(:items_limit, limit: MAX_ITEMS) if current_cart.items.size >= MAX_ITEMS

      validate_quantity!(variant, quantity)
      replace_group_sibling(current_cart, variant, parent_item) if parent_item
      suggestion = suggestion_for(variant, parent_item)
      current_cart.items.create!(
        variant: variant, parent_item: parent_item, sku: variant.sku, name: variant.display_name, quantity: quantity,
        kind: suggestion&.dig(:kind) || (variant.product.service? ? 'service' : 'product'),
        unit_price: suggestion&.dig(:price) || variant.effective_price, added_by: added_by
      ).tap { |item| add_automatic_services(current_cart, item) unless parent_item }
    end
  end

  def update_quantity(item, quantity)
    mutate_items(item.cart) { |current_cart| change_quantity(cart_item!(current_cart, item), quantity.to_d) }
  end

  # Removing an item also removes what was offered with it.
  def remove_item(item)
    mutate_items(item.cart) { |current_cart| cart_item!(current_cart, item).destroy! }
  end

  # How the customer will pay; the change only matters in cash.
  def choose_payment(payment_method:, pay_on_delivery: false, change_for: nil)
    with_open_cart(cart) do |current_cart|
      current_cart.update!(payment_method: payment_method.presence, pay_on_delivery: ActiveModel::Type::Boolean.new.cast(pay_on_delivery) || false,
                           change_for: (change_for.presence if payment_method == 'cash'))
    end
  end

  # Codes are matched ignoring case; a coupon that doesn't hold for the cart now is refused with why.
  def apply_coupon(code)
    coupon = conversation.account.catalog_coupons.find_by(code: code.to_s.strip.upcase)
    raise cart_error(:coupon_not_found) unless coupon

    with_open_cart(cart) do |current_cart|
      Catalog::CouponService.new(coupon: coupon, cart: current_cart).check!
      current_cart.update!(coupon: coupon)
    end
  end

  def remove_coupon
    current_cart = Catalog::Cart.open_for(conversation)
    with_open_cart(current_cart) { current_cart.update!(coupon: nil) } if current_cart
  end

  # The customer sent their WhatsApp cart: it replaces ours, at the prices they saw.
  def replace_with_order(order_items, ordered_at: Time.current)
    Catalog::Cart.transaction do
      Conversation.lock.find(conversation.id)
      next if Catalog::Cart.where(conversation: conversation).exists?(['customer_ordered_at > ?', ordered_at])

      current_cart = cart
      current_cart.with_lock do
        next unless current_cart.status == 'open'

        replace_cart_items(current_cart, order_items)
        current_cart.update!(customer_ordered_at: ordered_at)
        current_cart
      end
    end
  end

  # What the rules offer with the products in the cart that the cart doesn't have yet, the
  # ones closest to what the conversation is about first.
  def suggestions
    in_cart = cart.items.to_set(&:variant_id)
    ActiveRecord::Associations::Preloader.new(records: cart.items.to_a, associations: { variant: { product: :default_variant } }).call
    rules = Catalog::SuggestionsService.rules_for(conversation.account)
    candidates = cart.items.select { |item| item.parent_item_id.nil? && item.variant&.product }.flat_map do |item|
      Catalog::SuggestionsService.new(product: item.variant.product, rules: rules).perform
                                 .reject { |suggestion| in_cart.include?(suggestion[:variant].id) }
                                 .map { |suggestion| suggestion.merge(parent_item: item) }
    end
    candidates = candidates.uniq { |suggestion| suggestion[:variant].id }
                           .sort_by.with_index { |suggestion, index| [Catalog::Rule::KINDS.index(suggestion[:kind]), index] }
    rank_by_conversation(candidates).first(MAX_SUGGESTIONS)
  end

  # The customer reads it, so it is in the account's language whoever sends it.
  def summary_text(header: nil)
    I18n.with_locale(conversation.account.locale) do
      lines = cart.items.map do |item|
        I18n.t('catalog.cart.summary_line', quantity: item.quantity.to_s('F').delete_suffix('.0'), name: item.name,
                                            total: Catalog.format_price(item.total))
      end
      [header || I18n.t('catalog.cart.summary_header'), *lines, *delivery_lines, *discount_lines,
       I18n.t('catalog.cart.summary_total', total: Catalog.format_price(cart.total)), payment_line].compact.join("\n")
    end
  end

  private

  def with_open_cart(current_cart)
    current_cart.with_lock do
      raise CustomExceptions::Catalog::OrderError.new(reason: :cart_closed) unless current_cart.status == 'open'

      yield current_cart
    end
  end

  def mutate_items(current_cart = cart)
    with_open_cart(current_cart) do
      result = yield current_cart
      current_cart.reload if current_cart.checkout_step.present?
      current_cart.items.reset
      result
    end
  end

  def cart_item!(current_cart, item)
    current_cart.items.find_by(id: item.id) || raise(cart_error(:item_missing))
  end

  def change_quantity(item, quantity)
    return item.destroy! unless quantity.positive?

    # Items from a WhatsApp order may have a SKU the catalog no longer has.
    validate_quantity!(item.variant, quantity, replacing: item) if item.variant
    item.update!(quantity: quantity)
    item.child_items.select(&:automatic).each { |child| child.update!(quantity: quantity) }
  end

  # One service of each group per item: picking "Complete assembly" drops "Simple assembly".
  def replace_group_sibling(current_cart, variant, parent_item)
    group_id = variant.product.service_group_id
    return unless group_id

    current_cart.items.select { |item| item.parent_item_id == parent_item.id && item.variant&.product&.service_group_id == group_id }
                .each(&:destroy!)
  end

  # Services of automatic rules come with the product, at the rule price and the product's quantity;
  # the first by rule order of each group.
  def add_automatic_services(current_cart, item)
    automatic = Catalog::SuggestionsService.new(product: item.variant.product).perform.select { |suggestion| suggestion[:rule].automatic }
    automatic.uniq { |suggestion| suggestion[:product].service_group_id || [:product, suggestion[:product].id] }.each do |suggestion|
      service = suggestion[:variant]
      current_cart.items.create!(
        variant: service, parent_item: item, sku: service.sku, name: service.display_name, quantity: item.quantity, kind: 'service',
        unit_price: suggestion[:price], added_by: added_by, automatic: true
      )
    end
  end

  def replace_cart_items(current_cart, order_items)
    current_cart.items.destroy_all
    variants = conversation.account.catalog_variants.where(sku: order_items.pluck(:sku)).includes(:product).index_by(&:sku)
    order_items.each do |item|
      variant = variants[item[:sku]]
      current_cart.items.create!(variant: variant, sku: item[:sku], name: variant&.display_name || item[:sku],
                                 quantity: item[:quantity], unit_price: item[:price], added_by: 'customer')
    end
  end

  # The chosen freight, or every option that delivers so the customer can choose one.
  def delivery_lines
    lines = []
    freight = cart.freight
    if freight&.dig('to_arrange')
      lines << I18n.t('catalog.cart.summary_freight_to_arrange')
    elsif freight
      lines << I18n.t('catalog.cart.summary_freight', name: freight['name'], total: Catalog.format_price(freight['value']),
                                                      count: freight['lead_days'].to_i)
    elsif (options = cart.freight_options.select { |option| option['value'] }).any?
      lines << I18n.t('catalog.cart.summary_freight_options')
      options.each do |option|
        lines << I18n.t('catalog.cart.summary_freight_option', name: option['name'], total: Catalog.format_price(option['value']),
                                                               count: option['lead_days'].to_i)
      end
    end
    lines << I18n.t('catalog.cart.summary_address', address: Catalog.format_address(cart.delivery_address)) if cart.delivery_address
    lines
  end

  def discount_lines
    coupon_discount = cart.coupon_discount
    payment_discount = cart.payment_discount
    [
      (I18n.t('catalog.cart.summary_discount', code: cart.coupon.code, total: Catalog.format_price(coupon_discount)) if coupon_discount.positive?),
      (I18n.t('catalog.cart.summary_payment_discount', total: Catalog.format_price(payment_discount)) if payment_discount.positive?)
    ].compact
  end

  def payment_line
    return unless cart.payment_method

    method = I18n.t("catalog.payment_methods.#{cart.payment_method}")
    method = I18n.t('catalog.cart.summary_change_for', method: method, amount: Catalog.format_price(cart.change_for)) if cart.change_for
    I18n.t(cart.pay_on_delivery ? 'catalog.cart.summary_payment_on_delivery' : 'catalog.cart.summary_payment', method: method)
  end

  def validate_quantity!(variant, quantity, replacing: nil)
    name = variant.display_name
    raise cart_error(:unavailable, name: name) unless variant.active && variant.product.active
    raise cart_error(:whole_quantity, name: name) if variant.product.sale_method == 'unit' && quantity.frac.nonzero?
    raise cart_error(:quantity_limit, limit: MAX_QUANTITY) if quantity > MAX_QUANTITY

    validate_stock!(variant, quantity, replacing) if added_by == 'ai'
  end

  # Counts the units of the variant already in the cart, offered with any product.
  def validate_stock!(variant, quantity, replacing)
    available = variant.available_quantity
    return if available.nil?

    current_cart = replacing ? replacing.cart : cart
    in_cart = current_cart.items.select { |item| item.variant_id == variant.id && item != replacing }.sum(&:quantity)
    return if in_cart + quantity <= available

    left = [available - in_cart, 0].max
    raise cart_error(:not_enough_stock, name: variant.display_name, available: ActiveSupport::NumberHelper.number_to_rounded(
      left, precision: 3, strip_insignificant_zeros: true
    ))
  end

  def cart_error(reason, **details)
    CustomExceptions::Catalog::CartError.new(reason: reason, **details)
  end

  # Keeps services, then essentials, then add-ons when there is nothing to compare: products not embedded, or the provider is down.
  def rank_by_conversation(candidates)
    product_ids = candidates.map { |suggestion| suggestion[:product].id }
    return candidates if candidates.size <= MAX_SUGGESTIONS || !Catalog::Product.where(id: product_ids).where.not(embedding: nil).exists?

    vector = conversation_vector
    return candidates if vector.blank?

    ranked_ids = Catalog::Product.where(id: product_ids).nearest_neighbors(:embedding, vector, distance: 'cosine').pluck(:id)
    candidates.sort_by.with_index { |suggestion, index| [ranked_ids.index(suggestion[:product].id) || ranked_ids.size, index] }
  end

  # What was said lately, embedded once per new message.
  def conversation_vector
    messages = conversation.messages.where(message_type: %i[incoming outgoing], private: false).where.not(content: [nil, ''])
                           .reorder(id: :desc).limit(CONVERSATION_MESSAGES_FOR_RANKING).to_a
    return if messages.empty?

    Rails.cache.fetch(['catalog_cart_conversation_embedding', conversation.id, messages.first.id], expires_in: CONVERSATION_EMBEDDING_TTL) do
      Cosmos::Llm::EmbeddingService.new(account: conversation.account).get_embedding(messages.reverse.map(&:content).join("\n"))
    end
  rescue Cosmos::Llm::EmbeddingService::EmbeddingsError
    nil
  end

  def suggestion_for(variant, parent_item)
    product = parent_item&.variant&.product
    return if product.nil?

    Catalog::SuggestionsService.new(product: product).perform.find { |suggestion| suggestion[:variant].id == variant.id }
  end
end
