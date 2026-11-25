class Cosmos::Tools::ViewOrdersTool < Cosmos::Tools::CatalogBaseTool
  read_only!

  RECENT_ORDERS = 5

  description 'Show the latest orders of the customer, with their status, payment and delivery'

  def perform(tool_context)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation
    return [].to_json unless conversation.contact_id

    orders = @assistant.account.catalog_orders.where(contact_id: conversation.contact_id).includes(:items).newest_first.limit(RECENT_ORDERS)
    orders.map { |order| order_payload(order) }.to_json
  end
end
