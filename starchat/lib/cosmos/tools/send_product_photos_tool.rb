class Cosmos::Tools::SendProductPhotosTool < Cosmos::Tools::CatalogBaseTool
  description "Send the photos of a product variant to the customer, at most #{Catalog::ProductPhotosService::MAX_PHOTOS + 1}, " \
              'followed by its product card with the Add button when it is in stock. ' \
              'Use it only when the customer asks to see photos or pictures of a product.'
  parameter :variant_id, type: 'integer', description: 'The variant_id returned by the catalog tools'

  def perform(tool_context, variant_id:)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation

    variant = catalog_variants.includes(:product).find_by(id: variant_id)
    # Colors named with numbers ("2779") get passed as ids: say where the right id is, so the model can retry.
    return "Variant #{variant_id} not found: pass a `variant_id` from the catalog tools, not a variant name or SKU" unless variant
    return 'This product has no photos: tell the customer and offer to describe it' unless variant.display_image

    # A repeated call in the same reply would send the same photos twice.
    sent = tool_context.state[:sent_photo_variant_ids] ||= []
    return "The photos of #{variant.display_name} were already sent in this reply" if sent.include?(variant.id)

    count = send_photos(tool_context, conversation, variant)
    sent << variant.id

    log_tool_usage('sent_product_photos', conversation_id: conversation.id, count: count)
    "Sent #{count} photos of #{variant.display_name} to the customer. Do not describe the photos."
  end

  private

  # The product card closes the sequence with its own photo and the Add button, so the other photos go before it.
  def send_photos(tool_context, conversation, variant)
    with_card = in_stock?(variant) && Catalog.sales_channel?(conversation.inbox)
    messages = Catalog::ProductPhotosService.new(conversation: conversation, variant: variant, sender: @assistant,
                                                 except_display_image: with_card).perform
    return messages.size unless with_card

    Catalog::ProductMessageService.new(conversation: conversation, variants: [variant], sender: @assistant).perform
    (tool_context.state[:sent_variant_ids] ||= []) << variant.id
    messages.size + 1
  end
end
