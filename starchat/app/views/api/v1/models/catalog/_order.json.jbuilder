json.id order.id
json.number order.number
json.source order.source
json.status order.status
json.payment_status order.payment_status
json.fulfillment_status order.fulfillment_status
json.overall_status order.overall_status
json.delivers order.delivers?
json.conversation_id order.conversation&.display_id
json.contact_id order.contact_id
json.seller_name order.seller&.name
json.customer_name order.customer_name
json.customer_phone order.customer_phone
json.customer_email order.customer_email
json.customer_document order.customer_document && Catalog::Document.format(order.customer_document)
json.delivery_address order.delivery_address
json.billing_address order.billing_address
json.freight order.freight
json.subtotal order.subtotal
json.discount order.discount
json.coupon_code order.coupon_code
json.freight_value order.freight_value
json.total order.total
json.paid_amount order.paid_amount
json.payment_method order.payment_method
json.pay_on_delivery order.pay_on_delivery
json.change_for order.change_for
json.checkout order.current_checkout
json.balance_due order.balance_due
json.notes order.notes
json.cancel_reason order.cancel_reason
json.customer_ordered_at order.customer_ordered_at
json.confirmed_at order.confirmed_at
json.ready_at order.ready_at
json.shipped_at order.shipped_at
json.delivered_at order.delivered_at
json.cancelled_at order.cancelled_at
json.created_at order.created_at
json.history order.history
json.payments order.payments do |payment|
  json.id payment.id
  json.payment_method payment.payment_method
  json.amount payment.amount
  json.tendered_amount payment.tendered_amount
  json.change_amount payment.change_amount
  json.reference payment.reference
  json.paid_at payment.paid_at
  json.created_by_name payment.created_by&.name
  json.receipt_name payment.receipt.attached? ? payment.receipt.filename.to_s : nil
  json.receipt_url payment.receipt.attached? ? rails_blob_url(payment.receipt) : nil
end
json.attachments order.attachments do |attachment|
  json.id attachment.id
  json.filename attachment.filename.to_s
  json.content_type attachment.content_type
  json.byte_size attachment.byte_size
  json.url rails_blob_url(attachment)
  json.created_at attachment.created_at
end
json.shipments order.shipments do |shipment|
  json.extract! shipment, :id, :status, :carrier, :tracking_code, :tracking_url, :shipped_at, :delivered_at, :notes, :created_at
end
json.items order.items do |item|
  image = item.variant&.display_image
  json.id item.id
  json.variant_id item.variant_id
  json.image_url(image && rails_representation_url(image.representation(resize_to_limit: [300, 300])))
  json.parent_item_id item.parent_item_id
  json.kind item.kind
  json.sku item.sku
  json.name item.name
  json.unit item.unit
  json.quantity item.quantity
  json.unit_price item.unit_price
  json.total item.total
end
