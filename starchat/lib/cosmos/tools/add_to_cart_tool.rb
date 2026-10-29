class Cosmos::Tools::AddToCartTool < Cosmos::Tools::CatalogBaseTool
  description 'Add a variant to the customer cart once they confirm they want it. For a service, essential item or add-on, ' \
              'pass the variant it goes with so it gets its rule price. Returns the cart and what to offer next.'
  param :variant_id, type: 'integer', desc: 'The variant_id to add'
  param :quantity, type: 'number', desc: 'How many units, 1 when not specified', required: false
  param :for_variant_id, type: 'integer', desc: 'The variant in the cart this item goes with, for services, essentials and add-ons',
                         required: false

  def perform(tool_context, variant_id:, quantity: 1, for_variant_id: nil)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation

    variant = catalog_variants.find_by(id: variant_id)
    return "Variant #{variant_id} not found" unless variant

    service = cart_service(conversation)
    parent_item = service.cart.items.find { |item| item.variant_id == for_variant_id.to_i } if for_variant_id
    service.add_item(variant: variant, quantity: quantity, parent_item: parent_item)
    log_tool_usage('added_to_cart', conversation_id: conversation.id, variant_id: variant.id)
    cart_payload(service).to_json
  end
end
