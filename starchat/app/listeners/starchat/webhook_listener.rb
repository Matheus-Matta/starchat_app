module Starchat::WebhookListener
  # Catalog events go out at once: an integration (an ERP, the store's systems) acts on a new order or product right away.
  CATALOG_WEBHOOK_QUEUE = :high

  def catalog_product_created(event)
    product = event.data[:product]
    deliver_catalog_webhooks(product.webhook_data.merge(event: __method__.to_s), product.account)
  end

  def catalog_product_updated(event)
    product = event.data[:product]
    payload = product.webhook_data.merge(event: __method__.to_s, changed_attributes: extract_changed_attributes(event))
    deliver_catalog_webhooks(payload, product.account)
  end

  # The product is gone by now: the model sends its data as it was before the destroy.
  def catalog_product_deleted(event)
    product_data = event.data[:product_data]
    account = Account.find_by(id: product_data[:account_id])
    return if account.nil?

    deliver_catalog_webhooks(product_data.merge(event: __method__.to_s), account)
  end

  def catalog_order_created(event)
    order = event.data[:order]
    deliver_catalog_webhooks(order.webhook_data.merge(event: __method__.to_s), order.account)
  end

  def catalog_order_updated(event)
    order = event.data[:order]
    payload = order.webhook_data.merge(event: __method__.to_s, changed_attributes: extract_changed_attributes(event))
    deliver_catalog_webhooks(payload, order.account)
  end

  def catalog_order_status_changed(event)
    order = event.data[:order]
    payload = order.webhook_data.merge(event: __method__.to_s, changed_attributes: extract_changed_attributes(event))
    deliver_catalog_webhooks(payload, order.account)
  end

  private

  def deliver_catalog_webhooks(payload, account)
    return unless account.api_and_webhooks_enabled?

    account.webhooks.account_type.each do |webhook|
      next unless webhook.subscriptions.include?(payload[:event])

      WebhookJob.set(queue: CATALOG_WEBHOOK_QUEUE).perform_later(webhook.url, payload, :account_webhook, secret: webhook.secret,
                                                                                                         delivery_id: SecureRandom.uuid)
    end
  end
end
