class Cosmos::Tools::SaveCustomerDocumentTool < Cosmos::Tools::CatalogBaseTool
  description 'Save the CPF or CNPJ the customer gave for the order. Refuses numbers with wrong check digits.'
  parameter :document, type: 'string', description: 'The CPF or CNPJ, as the customer typed it'

  def perform(tool_context, document:)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation&.contact

    contact = conversation.contact
    profile = contact.catalog_customer_profile || contact.build_catalog_customer_profile(account: @assistant.account)
    profile.update!(document: document, document_source: 'cosmos')
    cart = Catalog::Cart.open_for(conversation)
    cart&.update!(customer_document: profile.document)
    log_tool_usage('saved_customer_document', conversation_id: conversation.id)
    return run_step(tool_context, conversation, &:address_step) if cart&.checkout_step == 'address'

    "Saved the #{profile.person_type == 'company' ? 'CNPJ' : 'CPF'}"
  rescue ActiveRecord::RecordInvalid
    'Not done: this CPF/CNPJ is not valid. Ask the customer to check the number.'
  end
end
