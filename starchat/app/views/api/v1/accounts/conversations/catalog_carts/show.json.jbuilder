if @cart
  json.id @cart.id
  json.source @cart.source
  json.customer_ordered_at @cart.customer_ordered_at
  json.sent_at @cart.sent_at
  json.total @cart.total
  json.items @cart.items do |item|
    json.id item.id
    json.variant_id item.variant_id
    json.parent_item_id item.parent_item_id
    json.kind item.kind
    json.sku item.sku
    json.name item.name
    json.quantity item.quantity
    json.unit_price item.unit_price
    json.total item.total
    json.added_by item.added_by
  end
  json.suggestions @suggestions do |suggestion|
    json.kind suggestion[:kind]
    json.price suggestion[:price]
    json.parent_item_id suggestion[:parent_item].id
    json.parent_name suggestion[:parent_item].name
    json.variant_id suggestion[:variant].id
    json.name suggestion[:variant].display_name
  end
else
  json.nil!
end
