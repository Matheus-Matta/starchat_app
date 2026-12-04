# Sends products to the customer. On a WhatsApp Cloud inbox with a Meta catalog they go
# as native product messages the customer can add to their WhatsApp cart; anywhere else,
# or when a product isn't in the Meta catalog, they go as cards with an Add button on
# WhatsApp Cloud and as a text list elsewhere. Sending the whole catalog opens the WhatsApp
# catalog there, and lists the given products elsewhere.
class Catalog::ProductMessageService
  # WhatsApp multi-product messages carry at most 30 products.
  MAX_PRODUCTS = 30

  pattr_initialize [:conversation!, :variants!, :sender!, { text: nil, whole_catalog: false }]

  def perform
    raise ArgumentError, "Send between 1 and #{MAX_PRODUCTS} products" unless variants.size.between?(1, MAX_PRODUCTS)

    # Meta only holds variants with an image (see MetaCatalogSyncService); with any missing, the cards would fail.
    return send_whole_catalog if whole_catalog && Catalog.whatsapp_catalog_id(conversation.inbox)

    native = Catalog.whatsapp_catalog_id(conversation.inbox).present? &&
             variants.all?(&:display_image)
    return send_add_cards if !native && Catalog.sales_channel?(conversation.inbox)

    # Cosmos sends products from a background job, so the customer's text follows the account language.
    content = I18n.with_locale(conversation.account.locale) { native ? intro : [intro, *variants.map { |variant| text_line(variant) }].join("\n") }
    conversation.messages.create!(
      message_type: :outgoing, account_id: conversation.account_id, inbox_id: conversation.inbox_id, sender: sender, content: content,
      content_attributes: { catalog_generated: true, catalog_items: (variants.map { |variant| item_attributes(variant) } if native) }.compact
    )
  end

  private

  # The catalog message shows the first product with an image as its thumbnail.
  def send_whole_catalog
    thumbnail = variants.find(&:display_image)
    conversation.messages.create!(
      message_type: :outgoing, account_id: conversation.account_id, inbox_id: conversation.inbox_id, sender: sender,
      content: text.presence || I18n.with_locale(conversation.account.locale) { I18n.t('catalog.whatsapp.catalog_body') },
      content_attributes: { catalog_generated: true, catalog_message: { thumbnail_sku: thumbnail&.sku }.compact }
    )
  end

  # One card per product, the image on top and the Add button below; the last card is returned.
  def send_add_cards
    I18n.with_locale(conversation.account.locale) do
      variants.map do |variant|
        image = variant.display_image
        conversation.messages.create!(
          message_type: :outgoing, account_id: conversation.account_id, inbox_id: conversation.inbox_id, sender: sender,
          content: text_line(variant).delete_prefix('• '),
          content_attributes: { catalog_generated: true, catalog_add: { variant_id: variant.id, button: I18n.t('catalog.whatsapp.add_button'),
                                                                        image_url: image && Rails.application.routes.url_helpers.rails_blob_url(image) }.compact }
        )
      end.last
    end
  end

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
