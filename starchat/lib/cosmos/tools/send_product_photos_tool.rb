class Cosmos::Tools::SendProductPhotosTool < Cosmos::Tools::CatalogBaseTool
  description "Send the photos of a product variant to the customer, at most #{Catalog::ProductPhotosService::MAX_PHOTOS}. " \
              'Use it only when the customer asks to see photos or pictures of a product.'
  parameter :variant_id, type: 'integer', description: 'The variant_id returned by the catalog tools'

  def perform(tool_context, variant_id:)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation

    variant = catalog_variants.includes(:product).find_by(id: variant_id)
    return "Variant #{variant_id} not found" unless variant

    # A repeated call in the same reply would send the same photos twice.
    sent = tool_context.state[:sent_photo_variant_ids] ||= []
    return "The photos of #{variant.display_name} were already sent in this reply" if sent.include?(variant.id)

    message = Catalog::ProductPhotosService.new(conversation: conversation, variant: variant, sender: @assistant).perform
    return 'This product has no photos: tell the customer and offer to describe it' unless message

    sent << variant.id

    log_tool_usage('sent_product_photos', conversation_id: conversation.id, count: message.attachments.size)
    "Sent #{message.attachments.size} photos of #{variant.display_name} to the customer. Do not describe the photos."
  end
end
