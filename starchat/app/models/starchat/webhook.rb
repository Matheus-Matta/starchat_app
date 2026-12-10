module Starchat::Webhook
  CATALOG_WEBHOOK_EVENTS = %w[catalog_product_created catalog_product_updated catalog_product_deleted
                              catalog_order_created catalog_order_updated catalog_order_status_changed].freeze

  def allowed_webhook_events
    super + CATALOG_WEBHOOK_EVENTS
  end
end
