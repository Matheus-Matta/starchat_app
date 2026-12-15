if @cart
  json.id @cart.id
  json.source @cart.source
  json.customer_ordered_at @cart.customer_ordered_at
  json.sent_at @cart.sent_at
  json.items_total @cart.items_total
  json.total @cart.total
  json.customer_document @cart.customer_document && Catalog::Document.format(@cart.customer_document)
  json.missing_customer_detail @cart.missing_customer_detail
  json.delivery_address @cart.delivery_address
  json.billing_address @cart.billing_address
  json.freight_options @cart.freight_options
  json.freight @cart.freight
  json.freight_quoted_at @cart.freight_quoted_at
  json.payment_method @cart.payment_method
  json.pay_on_delivery @cart.pay_on_delivery
  json.change_for @cart.change_for
  json.coupon_code @cart.coupon&.code
  json.coupon_discount @cart.coupon_discount
  json.coupon_error @cart.coupon_error
  json.payment_discount @cart.payment_discount
  json.discount @cart.discount
  json.items @cart.items.includes(variant: [{ image_attachment: :blob }, { product: { images_attachments: :blob } }]) do |item|
    image = item.variant&.display_image
    json.id item.id
    json.variant_id item.variant_id
    json.image_url(image && rails_representation_url(image.representation(resize_to_limit: [300, 300])))
    json.parent_item_id item.parent_item_id
    json.kind item.kind
    json.sku item.sku
    json.name item.name
    json.quantity item.quantity
    json.unit_price item.unit_price
    json.total item.total
    json.added_by item.added_by
    json.automatic item.automatic
  end
  json.suggestions @suggestions do |suggestion|
    image = suggestion[:variant].display_image
    json.kind suggestion[:kind]
    json.image_url(image && rails_representation_url(image.representation(resize_to_limit: [300, 300])))
    json.price suggestion[:price]
    json.parent_item_id suggestion[:parent_item].id
    json.parent_name suggestion[:parent_item].name
    json.variant_id suggestion[:variant].id
    json.name suggestion[:variant].display_name
  end
else
  json.nil!
end
