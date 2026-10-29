json.partial! 'api/v1/models/catalog/product', product: @product
json.kit_components @product.kit_components.includes(variant: :product) do |component|
  json.id component.id
  json.variant_id component.variant_id
  json.sku component.variant.sku
  json.name component.variant.display_name
  json.quantity component.quantity
end
