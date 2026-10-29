# Sends products to the customer. On a WhatsApp Cloud inbox with a Meta catalog they go
# as native product messages the customer can add to their WhatsApp cart; anywhere else
# they go as a text list.
class Catalog::ProductMessageService
  # WhatsApp multi-product messages carry at most 30 products.
  MAX_PRODUCTS = 30

  pattr_initialize [:conversation!, :variants!, :sender!, { text: nil }]

  def perform
    raise ArgumentError, "Send between 1 and #{MAX_PRODUCTS} products" unless variants.size.between?(1, MAX_PRODUCTS)

    native = Catalog.whatsapp_catalog_id(conversation.inbox).present?
    conversation.messages.create!(
      message_type: :outgoing, account_id: conversation.account_id, inbox_id: conversation.inbox_id, sender: sender,
      content: native ? intro : [intro, *variants.map { |variant| text_line(variant) }].join("\n"),
      content_attributes: native ? { catalog_items: variants.map { |variant| item_attributes(variant) } } : {}
    )
  end

  private

  def intro
    text.presence || I18n.t('catalog.whatsapp.products_body')
  end

  def text_line(variant)
    I18n.t('catalog.whatsapp.product_line', name: variant.display_name, price: Catalog.format_price(variant.effective_price))
  end

  def item_attributes(variant)
    {
      sku: variant.sku, name: variant.display_name, price: variant.effective_price.to_s,
      category: variant.product.category&.name
    }
  end
end
