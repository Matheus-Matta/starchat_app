json.payload @categories do |category|
  json.partial! 'api/v1/models/catalog/category', category: category
  json.products_count @products_counts.fetch(category.id, 0)
end
