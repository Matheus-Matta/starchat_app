# Builds the open cart of a conversation. Items offered alongside a product keep the
# price and kind their rule gives them.
class Catalog::CartService
  pattr_initialize [:conversation!, :added_by!]

  def cart
    @cart ||= Catalog::Cart.open_for(conversation) ||
              Catalog::Cart.create!(account_id: conversation.account_id, conversation: conversation, contact: conversation.contact,
                                    inbox: conversation.inbox, source: added_by)
  end

  def add_item(variant:, quantity: 1, parent_item: nil)
    existing = cart.items.find { |item| item.variant_id == variant.id && item.parent_item_id == parent_item&.id }
    return existing.tap { |item| item.update!(quantity: item.quantity + quantity.to_d) } if existing

    suggestion = suggestion_for(variant, parent_item)
    cart.items.create!(
      variant: variant, parent_item: parent_item, sku: variant.sku, name: variant.display_name, quantity: quantity,
      kind: suggestion&.dig(:kind) || (variant.product.service? ? 'service' : 'product'),
      unit_price: suggestion&.dig(:price) || variant.effective_price, added_by: added_by
    )
  end

  def update_quantity(item, quantity)
    quantity.to_d.positive? ? item.update!(quantity: quantity) : remove_item(item)
  end

  # Removing an item also removes what was offered with it, so the loaded items are reset.
  def remove_item(item)
    item.destroy!
    cart.items.reset
  end

  # The customer sent their WhatsApp cart: it replaces ours, at the prices they saw.
  def replace_with_order(order_items)
    Catalog::Cart.transaction do
      cart.items.destroy_all
      variants = conversation.account.catalog_variants.where(sku: order_items.pluck(:sku)).includes(:product).index_by(&:sku)
      order_items.each do |order_item|
        variant = variants[order_item[:sku]]
        cart.items.create!(variant: variant, sku: order_item[:sku], name: variant&.display_name || order_item[:sku],
                           quantity: order_item[:quantity], unit_price: order_item[:price], added_by: 'customer')
      end
      cart.update!(customer_ordered_at: Time.current)
    end
    cart
  end

  # What the rules offer with each product in the cart that the cart doesn't have yet.
  def suggestions
    in_cart = cart.items.to_set(&:variant_id)
    cart.items.select { |item| item.parent_item_id.nil? && item.variant&.product }.flat_map do |item|
      Catalog::SuggestionsService.new(product: item.variant.product).perform
                                 .reject { |suggestion| in_cart.include?(suggestion[:variant].id) }
                                 .map { |suggestion| suggestion.merge(parent_item: item) }
    end
  end

  def summary_text
    lines = cart.items.map do |item|
      I18n.t('catalog.cart.summary_line', quantity: item.quantity.to_s('F').delete_suffix('.0'), name: item.name,
                                          total: Catalog.format_price(item.total))
    end
    [I18n.t('catalog.cart.summary_header'), *lines, I18n.t('catalog.cart.summary_total', total: Catalog.format_price(cart.total))].join("\n")
  end

  private

  def suggestion_for(variant, parent_item)
    product = parent_item&.variant&.product
    return if product.nil?

    Catalog::SuggestionsService.new(product: product).perform.find { |suggestion| suggestion[:variant].id == variant.id }
  end
end
