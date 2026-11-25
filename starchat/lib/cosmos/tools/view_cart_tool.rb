class Cosmos::Tools::ViewCartTool < Cosmos::Tools::CatalogBaseTool
  read_only!

  description 'Show the customer cart with its total and what to offer next'

  def perform(tool_context)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation
    # Looking doesn't open a cart: adding the first item does.
    return 'The cart is empty' unless Catalog::Cart.open_for(conversation)

    cart_payload(cart_service(conversation)).to_json
  end
end
