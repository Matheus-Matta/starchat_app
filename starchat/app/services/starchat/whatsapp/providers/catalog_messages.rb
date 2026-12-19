# Sends catalog products as native WhatsApp product messages: one product as a single
# product message, several as a multi-product message grouped by category, and the
# whole catalog as a catalog message. A payment link goes as a link button, a product
# outside the Meta catalog as a card with an Add button, and a sales step list (freight,
# ways to pay) as a list message. A photo with reply buttons goes as a button message with
# the photo on top, which a media message can't carry.
module Starchat::Whatsapp::Providers::CatalogMessages
  INTERACTIVE_KEYS = %w[catalog_items catalog_message cta_url catalog_list catalog_add].freeze
  LIST_TITLE_LIMIT = 24
  LIST_DESCRIPTION_LIMIT = 72
  LIST_BUTTON_LIMIT = 20
  # The id of an Add button reply; the incoming message puts the variant in the cart.
  ADD_BUTTON_PREFIX = 'catalog_add:'.freeze

  CATALOG_API_VERSION = 'v24.0'.freeze
  MAX_SECTIONS = 10
  SECTION_TITLE_LIMIT = 24
  HEADER_LIMIT = 60
  BODY_LIMIT = 1024

  def send_message(phone_number, message)
    attributes = message.content_attributes
    return super if INTERACTIVE_KEYS.none? { |key| attributes[key].present? } && !photo_with_buttons?(message)

    response = HTTParty.post(
      "#{phone_id_path(CATALOG_API_VERSION)}/messages",
      headers: api_headers,
      body: { messaging_product: 'whatsapp', **recipient_params(phone_number), type: 'interactive',
              interactive: I18n.with_locale(whatsapp_channel.account.locale) { catalog_interactive(message) } }.to_json
    )
    process_response(response, message)
  end

  private

  def photo_with_buttons?(message)
    message.content_type == 'input_select' && message.attachments.first&.file_type == 'image'
  end

  def catalog_interactive(message)
    return photo_buttons_interactive(message) if photo_with_buttons?(message)
    return cta_url_interactive(message) if message.content_attributes['cta_url']
    return list_interactive(message) if message.content_attributes['catalog_list']
    return add_button_interactive(message) if message.content_attributes['catalog_add']
    return whole_catalog_interactive(message) if message.content_attributes['catalog_message']

    items = message.content_attributes['catalog_items']
    catalog_id = whatsapp_channel.provider_config.fetch('catalog_id')
    body = { text: message.content.to_s.truncate(BODY_LIMIT) }

    return { type: 'product', body: body, action: { catalog_id: catalog_id, product_retailer_id: items.first['sku'] } } if items.one?

    {
      type: 'product_list', body: body,
      header: { type: 'text', text: I18n.t('catalog.whatsapp.products_header').truncate(HEADER_LIMIT) },
      action: { catalog_id: catalog_id, sections: catalog_sections(items) }
    }
  end

  # The link is in the text for the other channels; the button carries it here.
  def cta_url_interactive(message)
    link = message.content_attributes['cta_url']
    {
      type: 'cta_url', body: { text: message.content.to_s.sub(link['url'], '').strip.truncate(BODY_LIMIT) },
      action: { name: 'cta_url', parameters: { display_text: link['display_text'], url: link['url'] } }
    }
  end

  def list_interactive(message)
    list = message.content_attributes['catalog_list']
    rows = list['rows'].map do |row|
      { id: row['id'], title: row['title'].truncate(LIST_TITLE_LIMIT), description: row['description']&.truncate(LIST_DESCRIPTION_LIMIT) }.compact
    end
    {
      type: 'list', body: { text: message.content.to_s.truncate(BODY_LIMIT) },
      action: { button: list['button'].truncate(LIST_BUTTON_LIMIT), sections: [{ rows: rows }] }
    }
  end

  # The reply buttons of a Cosmos answer carried by the card follow its Add button.
  def add_button_interactive(message)
    product = message.content_attributes['catalog_add']
    add = { type: 'reply', reply: { id: "#{ADD_BUTTON_PREFIX}#{product['variant_id']}", title: product['button'] } }
    {
      type: 'button', body: { text: message.content.to_s.truncate(BODY_LIMIT) },
      header: ({ type: 'image', image: card_image(message, product['image_url']) } if product['image_url']),
      action: { buttons: [add, *create_buttons(message.content_attributes['items'].to_a)] }
    }.compact
  end

  def card_image(message, link)
    attachment = message.attachments.first
    (Whatsapp::MediaUploadService.new(whatsapp_channel, attachment).perform if attachment) || { link: link }
  end

  def photo_buttons_interactive(message)
    attachment = message.attachments.first
    {
      type: 'button', body: { text: message.outgoing_content.to_s.truncate(BODY_LIMIT) },
      header: { type: 'image', image: Whatsapp::MediaUploadService.new(whatsapp_channel, attachment).perform || { link: attachment.download_url } },
      action: { buttons: create_buttons(message.content_attributes['items']) }
    }
  end

  def whole_catalog_interactive(message)
    thumbnail_sku = message.content_attributes['catalog_message']['thumbnail_sku']
    {
      type: 'catalog_message', body: { text: message.content.to_s.truncate(BODY_LIMIT) },
      action: { name: 'catalog_message', parameters: ({ thumbnail_product_retailer_id: thumbnail_sku } if thumbnail_sku) }.compact
    }
  end

  def catalog_sections(items)
    groups = items.group_by { |item| item['category'].presence || I18n.t('catalog.whatsapp.other_section') }
    groups = { I18n.t('catalog.whatsapp.products_header') => items } if groups.size > MAX_SECTIONS

    groups.map do |title, section_items|
      { title: title.truncate(SECTION_TITLE_LIMIT), product_items: section_items.map { |item| { product_retailer_id: item['sku'] } } }
    end
  end
end
