class Cosmos::Tools::AddToCartTool < Cosmos::Tools::CatalogBaseTool
  description 'Put a variant in the customer cart as soon as their words show they want it (no Add tap needed), or change how many they want: the quantity ' \
              'is the total for that item, so calling again with the same variant sets it instead of adding more. For a ' \
              'service, essential item or add-on, pass the variant it goes with so it gets its rule price. Returns the cart ' \
              'and what to offer next.'
  parameter :variant_id, type: 'integer', description: 'The variant_id to put in the cart'
  parameter :quantity, type: 'number', description: 'The total quantity the customer wants, 1 when not specified', required: false
  parameter :for_variant_id, type: 'integer', description: 'The variant in the cart this item goes with, for services, essentials and add-ons',
                             required: false

  def perform(tool_context, variant_id:, quantity: nil, for_variant_id: nil)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation

    variant = catalog_variants.find_by(id: variant_id)
    return "Variant #{variant_id} is not for sale" unless variant

    if for_variant_id
      parent_item = Catalog::Cart.open_for(conversation)&.items&.find { |item| item.variant_id == for_variant_id.to_i && item.parent_item_id.nil? }
      return "Variant #{for_variant_id} is not a product in the cart; add the product first" unless parent_item
    end

    service = cart_service(conversation)
    quantity = quantity.presence || 1
    service.add_item(variant: variant, quantity: quantity, parent_item: parent_item, replace_quantity: true)
    log_tool_usage('added_to_cart', conversation_id: conversation.id, variant_id: variant.id)
    cart_payload(service).to_json
  end
end
