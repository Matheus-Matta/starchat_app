# Where an open cart goes and what the delivery costs, as a Starrp order inherits it from
# its customer: the default address is the delivery address, billing goes to the delivery
# address or to the one marked for billing, and every active freight table is quoted for
# the delivery CEP. The agent or the customer then picks one of the options.
class Catalog::CartDeliveryService
  pattr_initialize [:cart!]

  # A sale being closed (Catalog::SalesFlowService) goes back to confirming the address when
  # the address or the freight changes: the freight list and the summary sent no longer hold.
  def refresh
    profile = contact&.catalog_customer_profile
    delivery = contact&.catalog_addresses&.find(&:is_default)
    billing = contact&.catalog_addresses&.find(&:is_billing)
    same_billing = profile.nil? || profile.billing_same_as_delivery || billing.nil? || billing == delivery
    options = delivery ? quote(delivery.zip_code) : []

    cart.with_lock do
      next unless cart.status == 'open'

      cart.assign_attributes(customer_document: profile&.document, delivery_address: delivery&.to_snapshot,
                             billing_address: same_billing ? nil : billing.to_snapshot, freight_options: options.map { |option| option.except('retryable') },
                             freight: kept_choice(options, delivery), freight_quoted_at: delivery && Time.current)
      cart.checkout_step = 'address' if cart.checkout_step && (cart.delivery_address_changed? || cart.freight_changed?)
      cart.save!
    end
    cart
  end

  def choose(table_id)
    cart.with_lock do
      raise CustomExceptions::Catalog::OrderError.new(reason: :cart_closed) unless cart.status == 'open'

      option = cart.freight_options.find { |item| item['table_id'] == table_id.to_i && item['value'] }
      raise CustomExceptions::Catalog::CartError.new(reason: :freight_unavailable) unless option

      cart.freight = option
      cart.checkout_step = 'address' if cart.checkout_step && cart.freight_changed?
      cart.save!
    end
    cart
  end

  private

  def contact
    cart.contact
  end

  def quote(zip_code)
    Catalog::FreightQuoteService.new(account: cart.account, zip_code: zip_code).perform.map do |quote|
      { 'table_id' => quote.table.id, 'name' => quote.table.name, 'value' => quote.value&.to_s, 'lead_days' => quote.lead_days,
        'detail' => quote.detail, 'error' => quote.error, 'retryable' => quote.retryable }.compact
    end
  rescue Catalog::FreightQuoteService::Unavailable => e
    [{ 'error' => e.message }]
  end

  # A new address or a new quote keeps the chosen table when it still delivers, at its new value.
  # When the table fails to quote the same CEP (the distance API down), the choice stays as it was.
  def kept_choice(options, delivery)
    chosen = cart.freight
    return unless chosen

    option = options.find { |item| item['table_id'] == chosen['table_id'] }
    return option if option&.dig('value')

    chosen if option&.dig('retryable') && cart.delivery_address&.dig('zip_code') == delivery&.zip_code
  end
end
