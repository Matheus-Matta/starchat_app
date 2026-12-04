# Saves the address the customer gave. The CEP fills in what they left out, and saving a
# delivery address quotes the freight of the cart at once.
class Cosmos::Tools::SaveCustomerAddressTool < Cosmos::Tools::CatalogBaseTool
  # The parts the CEP fills in when the customer left them out; the complement and reference
  # are only what the customer gave, so a correction can clear them.
  CEP_FIELDS = %i[street district city state].freeze

  description 'Save the address the customer gave, after reading it back to them. The CEP fills in street, district, city and ' \
              'state when missing. A delivery address becomes the one orders go to and returns the cart with the freight options.'
  parameter :zip_code, type: 'string', description: 'The CEP'
  parameter :number, type: 'string', description: 'The building number, or "s/n"'
  parameter :street, type: 'string', description: 'The street, when the customer gave it', required: false
  parameter :complement, type: 'string', description: 'Apartment, block, floor...; leave empty when there is none', required: false
  parameter :district, type: 'string', description: 'The district, when the customer gave it', required: false
  parameter :city, type: 'string', description: 'The city, when the customer gave it', required: false
  parameter :state, type: 'string', description: 'The two-letter state, when the customer gave it', required: false
  parameter :reference, type: 'string', description: 'A landmark that helps the delivery', required: false
  parameter :purpose, type: 'string', description: 'delivery (default) or billing', required: false

  def perform(tool_context, zip_code:, number:, purpose: nil, **given)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation&.contact

    found = Catalog::ZipLookupService.new(zip_code: zip_code).perform || {}
    billing = purpose.to_s.strip == 'billing'
    cart = Catalog::Cart.open_for(conversation)
    # A correction (the number, the complement) updates the address of that CEP instead of adding another.
    address = conversation.contact.catalog_addresses.find_or_initialize_by(zip_code: Catalog.normalize_zip(zip_code), is_billing: billing)
    address.update!(
      account: @assistant.account, **found.symbolize_keys.slice(*CEP_FIELDS, :city_ibge), **given.slice(*CEP_FIELDS).compact_blank,
      complement: given[:complement].presence, reference: given[:reference].presence, number: number,
      label: address_label(billing), is_default: !billing
    )
    log_tool_usage('saved_customer_address', conversation_id: conversation.id)
    billing_profile(conversation.contact) if billing
    return { saved: Catalog.format_address(address.to_snapshot), freight_options: quote_payload(address.zip_code) }.to_json unless cart

    Catalog::CartDeliveryService.new(cart: cart).refresh
    # Closing the sale, the saved address goes to the customer with the Confirm button.
    return run_step(tool_context, conversation, &:address_step) if cart.checkout_step == 'address' && !billing

    cart_payload(cart_service(conversation)).merge(saved: Catalog.format_address(address.to_snapshot)).to_json
  rescue ActiveRecord::RecordInvalid => e
    "Not done: #{e.record.errors.full_messages.to_sentence}. Ask the customer for the missing or wrong part of the address."
  end

  private

  def address_label(billing)
    I18n.with_locale(@assistant.account.locale) { I18n.t(billing ? 'catalog.customer.billing_label' : 'catalog.customer.delivery_label') }
  end

  def billing_profile(contact)
    profile = contact.catalog_customer_profile || contact.build_catalog_customer_profile(account: @assistant.account)
    profile.update!(billing_same_as_delivery: false)
  end
end
