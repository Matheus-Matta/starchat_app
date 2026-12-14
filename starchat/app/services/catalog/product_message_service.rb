# Sends products to the customer. On a WhatsApp Cloud inbox with a Meta catalog they go
# as native product messages the customer can add to their WhatsApp cart; anywhere else,
# or when a product isn't in the Meta catalog, they go as cards with an Add button on
# WhatsApp Cloud and as a text list elsewhere. Sending the whole catalog opens the WhatsApp
# catalog there, and lists the given products elsewhere. With skip_external_send the
# messages are saved for the caller to send.
class Catalog::ProductMessageService
  # WhatsApp multi-product messages carry at most 30 products.
  MAX_PRODUCTS = 30

  pattr_initialize [:conversation!, :variants!, :sender!, { text: nil, whole_catalog: false, skip_external_send: false }]

  # Every message sent, as one call can send several cards; perform returns the last.
  attr_reader :messages

  def perform
    raise ArgumentError, "Send between 1 and #{MAX_PRODUCTS} products" unless variants.size.between?(1, MAX_PRODUCTS)

    # Meta only holds variants with an image (see MetaCatalogSyncService); with any missing, the cards would fail.
    @messages = if whole_catalog && Catalog.whatsapp_catalog_id(conversation.inbox)
                  [send_whole_catalog]
                elsif add_cards?
                  send_add_cards
                else
                  [send_list]
                end
    @messages.last
  end

  # The products go as cards with an Add button: on WhatsApp Cloud, when they are not all in its Meta catalog.
  def add_cards?
    !native? && Catalog.sales_channel?(conversation.inbox)
  end

  private

  def native?
    Catalog.whatsapp_catalog_id(conversation.inbox).present? && variants.all?(&:display_image)
  end

  # Cosmos sends products from a background job, so the customer's text follows the account language.
  def send_list
    native = native?
    content = I18n.with_locale(conversation.account.locale) { native ? intro : [intro, *variants.map { |variant| text_line(variant) }].join("\n") }
    conversation.messages.create!(
      message_type: :outgoing, account_id: conversation.account_id, inbox_id: conversation.inbox_id, sender: sender, content: content,
      skip_external_send: skip_external_send,
      content_attributes: { catalog_generated: true, catalog_items: (variants.map { |variant| item_attributes(variant) } if native) }.compact
    )
  end

  # The catalog message shows the first product with an image as its thumbnail.
  def send_whole_catalog
    thumbnail = variants.find(&:display_image)
    conversation.messages.create!(
      message_type: :outgoing, account_id: conversation.account_id, inbox_id: conversation.inbox_id, sender: sender,
      content: text.presence || I18n.with_locale(conversation.account.locale) { I18n.t('catalog.whatsapp.catalog_body') },
      content_attributes: { catalog_generated: true, catalog_message: { thumbnail_sku: thumbnail&.sku }.compact }
    )
  end

  # One card per product, the image on top and the Add button below. The image goes as a copy attached to the card,
  # uploaded to WhatsApp before the card is sent: by link, WhatsApp fetches it first and the reply's text overtakes the card.
  def send_add_cards
    I18n.with_locale(conversation.account.locale) do
      variants.map do |variant|
        image = variant.display_image
        message = conversation.messages.new(
          message_type: :outgoing, account_id: conversation.account_id, inbox_id: conversation.inbox_id, sender: sender,
          content: text_line(variant).delete_prefix('• '), skip_external_send: skip_external_send,
          content_attributes: { catalog_generated: true, catalog_add: { variant_id: variant.id, button: I18n.t('catalog.whatsapp.add_button'),
                                                                        image_url: image && Rails.application.routes.url_helpers.rails_blob_url(image) }.compact }
        )
        if image
          message.attachments.new(account_id: conversation.account_id, file_type: :image,
                                  file: { io: StringIO.new(image.download), filename: image.filename.to_s, content_type: image.content_type })
        end
        message.save!
        message
      end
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
