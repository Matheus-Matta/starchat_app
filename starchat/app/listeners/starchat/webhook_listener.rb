module Starchat::WebhookListener
  def catalog_product_created(event)
    product = event.data[:product]
    deliver_account_webhooks(product.webhook_data.merge(event: __method__.to_s), product.account)
  end

  def catalog_product_updated(event)
    product = event.data[:product]
    payload = product.webhook_data.merge(event: __method__.to_s, changed_attributes: extract_changed_attributes(event))
    deliver_account_webhooks(payload, product.account)
  end

  # The product is gone by now: the model sends its data as it was before the destroy.
  def catalog_product_deleted(event)
    product_data = event.data[:product_data]
    account = Account.find_by(id: product_data[:account_id])
    return if account.nil?

    deliver_account_webhooks(product_data.merge(event: __method__.to_s), account)
  end

  def catalog_order_created(event)
    order = event.data[:order]
    deliver_account_webhooks(order.webhook_data.merge(event: __method__.to_s), order.account)
  end

  def catalog_order_updated(event)
    order = event.data[:order]
    payload = order.webhook_data.merge(event: __method__.to_s, changed_attributes: extract_changed_attributes(event))
    deliver_account_webhooks(payload, order.account)
  end

  def catalog_order_status_changed(event)
    order = event.data[:order]
    payload = order.webhook_data.merge(event: __method__.to_s, changed_attributes: extract_changed_attributes(event))
    deliver_account_webhooks(payload, order.account)
  end
end
