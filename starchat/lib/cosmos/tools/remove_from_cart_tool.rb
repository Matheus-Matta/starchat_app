class Cosmos::Tools::RemoveFromCartTool < Cosmos::Tools::CatalogBaseTool
  description 'Remove an item from the customer cart, with what was offered with it. To change how many they want, ' \
              'call cosmos--tools--add_to_cart with the new total instead.'
  parameter :item_id, type: 'integer', description: 'The item_id from the cart'

  def perform(tool_context, item_id:)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation

    return 'The cart is empty' unless Catalog::Cart.open_for(conversation)

    service = cart_service(conversation)
    item = service.cart.items.find { |cart_item| cart_item.id == item_id.to_i }
    return "Item #{item_id} is not in the cart" unless item

    service.remove_item(item)
    cart_payload(service).to_json
  end
end
