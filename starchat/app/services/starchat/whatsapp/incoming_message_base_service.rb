module Starchat::Whatsapp::IncomingMessageBaseService
  private

  # The customer sent the cart they built from our catalog in WhatsApp.
  def create_regular_message(message)
    return super unless message_type == 'order'

    order_items = message[:order][:product_items].map do |item|
      { sku: item[:product_retailer_id], quantity: item[:quantity].to_d, price: item[:item_price].to_d, currency: item[:currency] }
    end
    names = account.catalog_variants.where(sku: order_items.pluck(:sku)).includes(:product).to_h { |variant| [variant.sku, variant.display_name] }

    create_message(message, source_id: message[:id])
    @message.content = message[:order][:text].presence || I18n.t('catalog.whatsapp.order_received', count: order_items.size)
    @message.content_attributes = @message.content_attributes.merge(
      catalog_order: { catalog_id: message[:order][:catalog_id], items: order_items.map { |item| item.merge(name: names[item[:sku]] || item[:sku]) } }
    )
    @message.save!
    Catalog::CartService.new(conversation: @conversation, added_by: 'customer').replace_with_order(order_items) if account.feature_enabled?('catalog')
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
