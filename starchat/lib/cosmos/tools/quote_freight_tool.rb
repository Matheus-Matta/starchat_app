class Cosmos::Tools::QuoteFreightTool < Cosmos::Tools::CatalogBaseTool
  read_only!

  description 'Quote the delivery with every freight table: to the CEP given, or to the customer delivery address on file. ' \
              'Returns each option with price and business days, or why it does not deliver there.'
  parameter :zip_code, type: 'string', description: 'The CEP to quote; leave empty to use the customer delivery address', required: false

  def perform(tool_context, zip_code: nil)
    return quote_payload(zip_code).to_json if zip_code.present?

    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation

    address = conversation.contact&.catalog_addresses&.find(&:is_default)
    return 'The customer has no delivery address yet: ask for their CEP' unless address

    # Only quotes: the cart keeps its freight and checkout step (Catalog::CartDeliveryService#refresh changes them).
    quote_payload(address.zip_code).to_json
  rescue Catalog::FreightQuoteService::Unavailable => e
    "Not done: #{e.message}"
  end
end
