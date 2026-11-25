json.payload @carts do |cart|
  json.id cart.id
  json.status cart.status
  json.conversation_id cart.conversation.display_id
  json.customer_ordered_at cart.customer_ordered_at
  json.updated_at cart.updated_at
  json.total cart.total
  json.customer_document cart.customer_document && Catalog::Document.format(cart.customer_document)
  json.delivery_address cart.delivery_address
  json.freight cart.freight
  json.items cart.items do |item|
    json.id item.id
    json.parent_item_id item.parent_item_id
    json.name item.name
    json.quantity item.quantity
    json.total item.total
  end
end
