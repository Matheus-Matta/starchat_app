# Saves the email the customer gave for the order on their contact, where the team sees it and the order keeps it.
class Cosmos::Tools::SaveCustomerEmailTool < Cosmos::Tools::CatalogBaseTool
  description 'Save the email the customer gave for the order on their contact.'
  parameter :email, type: 'string', description: 'The email, as the customer typed it'

  def perform(tool_context, email:)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation&.contact

    contact = conversation.contact
    contact.email = email.to_s.strip.downcase
    return "Not done: #{contact.errors.full_messages.to_sentence}. Ask the customer to check it." unless contact.save

    log_tool_usage('saved_customer_email', conversation_id: conversation.id)
    return run_step(tool_context, conversation, &:address_step) if Catalog::Cart.open_for(conversation)&.checkout_step == 'address'

    'Saved'
  end
end
