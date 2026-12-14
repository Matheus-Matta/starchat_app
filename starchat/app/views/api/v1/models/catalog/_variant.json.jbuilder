json.id variant.id
json.sku variant.sku
json.name variant.name
json.display_name variant.display_name
json.options variant.options
json.price variant.price
json.promotional_price variant.promotional_price
json.stock_quantity variant.stock_quantity
json.extract! variant, *Catalog::Variant::COMMERCE_ATTRIBUTES
json.on_sale variant.on_sale?
json.effective_price variant.effective_price
json.low_stock variant.low_stock?
json.available_quantity variant.available_quantity
json.active variant.active
json.is_default variant.is_default
json.position variant.position
json.image_url(variant.image.attached? ? rails_representation_url(variant.image.representation(resize_to_limit: [300, 300])) : nil)
json.image_source_url variant.image.attached? ? variant.image.blob.metadata['source_url'] : nil
