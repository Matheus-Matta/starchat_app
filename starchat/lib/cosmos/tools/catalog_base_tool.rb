# Shared by the catalog sales tools: they answer in JSON so the model reads ids,
# prices and stock exactly as the catalog has them.
class Cosmos::Tools::CatalogBaseTool < Cosmos::Tools::BasePublicTool
  private

  def catalog_products
    @assistant.account.catalog_products.where(active: true)
  end

  def catalog_variants
    @assistant.account.catalog_variants.where(active: true).joins(:product).where(catalog_products: { active: true })
  end

  def product_payload(product)
    {
      product_id: product.id, name: product.name, type: product.product_type, category: product.category&.path,
      brand: product.brand&.name, unit: product.unit,
      description: ActionController::Base.helpers.strip_tags(product.description).to_s.truncate(300).presence,
      variants: product.variants.select(&:active).map { |variant| variant_payload(variant) }
    }.compact
  end

  def variant_payload(variant)
    {
      variant_id: variant.id, sku: variant.sku, name: variant.name.presence, options: variant.options.presence,
      price: variant.price.to_s, promotional_price: variant.promotional_price&.to_s,
      in_stock: !variant.product.keeps_stock? || variant.stock_quantity.positive?
    }.compact
  end

  def cart_service(conversation)
    Catalog::CartService.new(conversation: conversation, added_by: 'ai')
  end

  def cart_payload(service)
    cart = service.cart
    {
      items: cart.items.map do |item|
        { item_id: item.id, variant_id: item.variant_id, name: item.name, kind: item.kind, quantity: item.quantity.to_s,
          unit_price: item.unit_price.to_s, parent_item_id: item.parent_item_id }.compact
      end,
      total: cart.total.to_s,
      offer_next: service.suggestions.map do |suggestion|
        { kind: suggestion[:kind], variant_id: suggestion[:variant].id, name: suggestion[:variant].display_name,
          price: suggestion[:price].to_s, for_variant_id: suggestion[:parent_item].variant_id }
      end
    }
  end
end
