class Cosmos::Tools::GetProductTool < Cosmos::Tools::CatalogBaseTool
  description 'Get a product with its variants, kit contents and what to offer with it: services, essential items and add-ons.'
  param :product_id, type: 'integer', desc: 'The product_id returned by the product search'

  def perform(_tool_context, product_id:)
    product = catalog_products.includes(:category, :brand, :variants, kit_components: { variant: :product }).find_by(id: product_id)
    return "Product #{product_id} not found" unless product

    product_payload(product).merge(
      kit_contents: product.kit_components.map { |component| { name: component.variant.display_name, quantity: component.quantity.to_s } }.presence,
      offer_with_it: Catalog::SuggestionsService.new(product: product).perform.map do |suggestion|
        { kind: suggestion[:kind], variant_id: suggestion[:variant].id, name: suggestion[:variant].display_name, price: suggestion[:price].to_s }
      end
    ).compact.to_json
  end

  private

  def safe_to_run_after_new_customer_message?
    true
  end
end
