json.id product.id
json.name product.name
json.reference product.reference
json.product_type product.product_type
json.sale_method product.sale_method
json.unit product.unit
json.description product.description
json.track_stock product.track_stock
json.active product.active
json.metafields product.metafields
json.stock_quantity product.stock_quantity
json.category product.category ? { id: product.category.id, name: product.category.name, path: product.category.path } : nil
json.brand product.brand&.slice(:id, :name)
json.service_group product.service_group&.slice(:id, :name)
json.payment_discounts(product.payment_discounts.map { |discount| discount.slice(:id, :kind, :value, :payment_methods) })
json.images product.images do |image|
  json.id image.id
  json.url rails_blob_url(image)
  json.source_url image.blob.metadata['source_url']
  json.thumb_url image.representable? ? rails_representation_url(image.representation(resize_to_limit: [300, 300])) : rails_blob_url(image)
end
json.variants product.variants do |variant|
  json.partial! 'api/v1/models/catalog/variant', variant: variant
end
json.created_at product.created_at
json.updated_at product.updated_at
