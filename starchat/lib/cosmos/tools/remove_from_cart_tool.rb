class Cosmos::Tools::RemoveFromCartTool < Cosmos::Tools::CatalogBaseTool
  description 'Remove an item from the customer cart, or lower its quantity'
  param :item_id, type: 'integer', desc: 'The item_id from the cart'
  param :quantity, type: 'number', desc: 'The quantity to keep; leave empty to remove the item', required: false

  def perform(tool_context, item_id:, quantity: nil)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation

    service = cart_service(conversation)
    item = service.cart.items.find { |cart_item| cart_item.id == item_id.to_i }
    return "Item #{item_id} is not in the cart" unless item

    service.update_quantity(item, quantity || 0)
    cart_payload(service).to_json
  end
end
