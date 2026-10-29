json.meta do
  json.total_count @products.total_count
  json.page @products.current_page
end

json.payload do
  json.array! @products do |product|
    json.partial! 'api/v1/models/catalog/product', product: product
  end
end
