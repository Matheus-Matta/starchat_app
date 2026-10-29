class Cosmos::Tools::SendProductsTool < Cosmos::Tools::CatalogBaseTool
  description 'Show products to the customer as WhatsApp product cards they can add to their WhatsApp cart (a text list on other ' \
              'channels). Use it to present options; do not repeat the product list in your reply afterwards.'
  param :variant_ids, type: 'string', desc: 'Comma-separated variant_ids to show, at most 30'
  param :message, type: 'string', desc: 'A short message shown with the products', required: false

  def perform(tool_context, variant_ids:, message: nil)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation

    ids = variant_ids.to_s.split(',').map(&:strip).compact_blank.map(&:to_i)
    variants = catalog_variants.includes(product: :category).where(id: ids).index_by(&:id).values_at(*ids).compact
    return 'None of these variants are available' if variants.empty?

    Catalog::ProductMessageService.new(conversation: conversation, variants: variants.first(Catalog::ProductMessageService::MAX_PRODUCTS),
                                       sender: @assistant, text: message).perform
    log_tool_usage('sent_products', conversation_id: conversation.id, count: variants.size)
    "Sent #{variants.size} products to the customer"
  end
end
