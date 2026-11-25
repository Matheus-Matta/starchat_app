json.payload @orders, partial: 'api/v1/models/catalog/order', as: :order
json.meta do
  json.total_count @orders.total_count
  json.status_counts @status_counts
end
