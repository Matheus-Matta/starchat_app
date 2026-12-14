class Cosmos::Tools::SendProductsTool < Cosmos::Tools::CatalogBaseTool
  # Fewer than a WhatsApp list allows: more options at once don't help the customer choose.
  MAX_PRODUCTS = 10

  description 'Show products to the customer as WhatsApp product cards they can add to their cart (a text list on other channels); ' \
              'a product with several options goes as one photo. They go before your text. Use it to present options; ' \
              'do not repeat the product list in your reply afterwards.'
  parameter :variant_ids, type: 'string', description: "Comma-separated variant_ids to show, at most #{MAX_PRODUCTS}"
  parameter :message, type: 'string', description: 'A short message shown with the products', required: false

  def perform(tool_context, variant_ids:, message: nil)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation

    ids = variant_ids.to_s.split(',').filter_map { |id| Integer(id.strip, exception: false) }.uniq
    return "Send between 1 and #{MAX_PRODUCTS} products at a time" unless ids.size.between?(1, MAX_PRODUCTS)

    # A repeated call in the same reply would send the same cards twice.
    sent = tool_context.state[:sent_variant_ids] ||= []
    ids -= sent
    return 'These products were already sent to the customer in this reply' if ids.empty?

    variants = catalog_variants.includes(product: :category).where(id: ids).index_by(&:id).values_at(*ids).compact
    variants = variants.select { |variant| in_stock?(variant) }
    return 'None of these variants are for sale and in stock' if variants.empty?

    options = stage_products(tool_context, conversation, variants, message)
    sent.concat(ids)
    log_tool_usage('sent_products', conversation_id: conversation.id, count: variants.size)

    skipped = ids - variants.map(&:id)
    result = "Sent #{variants.size} products to the customer, right before your text"
    result = "#{result}. Not sent because they are not for sale or out of stock: #{skipped.join(', ')}" if skipped.any?
    options.each do |product, names|
      result = "#{result}. #{product} has several options, so it went as one photo without the Add button: " \
               "ask which one they want, with quick_replies naming them (#{names.join(', ')})"
    end
    result
  end

  private

  # A product with several options goes as its main photo, as their cards would look alike;
  # returns the options of each such product, for the model to ask which one.
  def stage_products(tool_context, conversation, variants, message)
    service = Catalog::ProductMessageService.new(conversation: conversation, variants: variants, sender: @assistant)
    unless service.add_cards?
      stage_media(tool_context, 'products', variants, text: message)
      return {}
    end

    variants.group_by(&:product).each_with_object({}) do |(product, product_variants), options|
      names = product_variants.map { |variant| variant.display_name.delete_prefix(product.name).delete_prefix(' - ') }
      # Options without names that tell them apart go as their cards, each with its own photo, for the customer to see.
      if product_variants.one? || product_variants.first.display_image.nil? || names.compact_blank.uniq.size < names.size
        stage_media(tool_context, 'products', product_variants)
      else
        stage_media(tool_context, 'main_photo', product_variants.first(1))
        options[product.name] = names
      end
    end
  end
end
