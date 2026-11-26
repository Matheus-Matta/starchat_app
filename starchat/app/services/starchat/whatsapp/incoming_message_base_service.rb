module Starchat::Whatsapp::IncomingMessageBaseService
  private

  # The customer sent the cart they built from our catalog in WhatsApp, or tapped Add on a
  # product card: either way the cart changes here, before Cosmos reads the message.
  def create_regular_message(message)
    return add_from_button(message) if add_button_variant_id(message)
    return super unless message_type == 'order'

    order = message[:order]
    order = {} unless order.is_a?(Hash)
    products = order[:product_items]
    products = [] unless products.is_a?(Array)
    order_items = products.filter_map { |item| parse_catalog_item(item) }
    usable = products.present? && order_items.size == products.size
    record_catalog_order(message, order, order_items, usable: usable)
    return unless usable && account.feature_enabled?('catalog')

    timestamp = Integer(message[:timestamp].to_s, 10, exception: false)
    ordered_at = timestamp ? Time.zone.at(timestamp) : Time.current
    Catalog::CartService.new(conversation: @conversation, added_by: 'customer').replace_with_order(order_items, ordered_at: ordered_at)
  end

  def parse_catalog_item(item)
    return unless item.is_a?(Hash) && item[:currency] == Catalog::CURRENCY

    sku = item[:product_retailer_id].to_s.strip.presence
    quantity = BigDecimal(item[:quantity].to_s, exception: false)
    price = BigDecimal(item[:item_price].to_s, exception: false)
    return unless sku && quantity&.finite? && quantity.positive? && price&.finite? && price >= 0

    { sku: sku, quantity: quantity, price: price, currency: item[:currency] }
  end

  def record_catalog_order(message, order, order_items, usable:)
    names = account.catalog_variants.where(sku: order_items.pluck(:sku)).includes(:product).to_h { |variant| [variant.sku, variant.display_name] }
    create_message(message, source_id: message[:id])
    translation = usable ? 'catalog.whatsapp.order_received' : 'catalog.whatsapp.order_unusable'
    notice = I18n.with_locale(account.locale) { I18n.t(translation, count: order_items.size) }
    text = order[:text].presence
    @message.content = usable ? text || notice : [text, notice].compact.join("\n\n")
    @message.content_attributes = @message.content_attributes.merge(
      catalog_order: { catalog_id: order[:catalog_id], items: order_items.map { |item| item.merge(name: names[item[:sku]] || item[:sku]) } }
    )
    @message.save!
  end

  def add_button_variant_id(message)
    id = message.dig(:interactive, :button_reply, :id).to_s
    id.delete_prefix(Starchat::Whatsapp::Providers::CatalogMessages::ADD_BUTTON_PREFIX).to_i if
      id.start_with?(Starchat::Whatsapp::Providers::CatalogMessages::ADD_BUTTON_PREFIX) && account.feature_enabled?('catalog')
  end

  def add_from_button(message)
    variant = account.catalog_variants.find_by(id: add_button_variant_id(message))
    create_message(message, source_id: message[:id])
    @message.content = I18n.with_locale(account.locale) { I18n.t('catalog.whatsapp.added_from_button', name: variant&.display_name.to_s) }
    @message.save!
    Catalog::CartService.new(conversation: @conversation, added_by: 'customer').add_item(variant: variant) if variant
  rescue CustomExceptions::Catalog::CartError => e
    Rails.logger.info("[Catalog] Add button refused for conversation #{@conversation.id}: #{e.message}")
  end

  def process_statuses
    status = @processed_params[:statuses].first
    recipient = CampaignRecipient.find_by(account_id: inbox.account_id, inbox_id: inbox.id, source_id: status[:id])
    recipient&.update_from_whatsapp_status!(status)

    super

    return if recipient || @message
    return unless inbox.account.feature_enabled?(:whatsapp_campaign)
    return unless %w[delivered read failed].include?(status[:status].to_s)

    Campaigns::UpdateRecipientStatusJob.set(wait: 2.seconds).perform_later(inbox.id, status.to_h)
  end
end
