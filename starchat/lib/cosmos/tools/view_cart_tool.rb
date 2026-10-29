class Cosmos::Tools::ViewCartTool < Cosmos::Tools::CatalogBaseTool
  description 'Show the customer cart with its total and what to offer next'

  def perform(tool_context)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation

    cart_payload(cart_service(conversation)).to_json
  end

  private

  def safe_to_run_after_new_customer_message?
    true
  end
end
