json.id rule.id
json.kind rule.kind
json.scope rule.scope
json.position rule.position
json.price_min rule.price_min
json.price_max rule.price_max
json.price rule.price
json.active rule.active
json.automatic rule.automatic
json.suggested_product rule.suggested_product.slice(:id, :name, :product_type)
json.categories(rule.categories.map { |category| { id: category.id, name: category.name } })
json.products(rule.products.map { |product| product.slice(:id, :name) })
