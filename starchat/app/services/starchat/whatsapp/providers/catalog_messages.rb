# Sends catalog products as native WhatsApp product messages: one product as a single
# product message, several as a multi-product message grouped by category.
module Starchat::Whatsapp::Providers::CatalogMessages
  CATALOG_API_VERSION = 'v24.0'.freeze
  MAX_SECTIONS = 10
  SECTION_TITLE_LIMIT = 24
  HEADER_LIMIT = 60
  BODY_LIMIT = 1024

  def send_message(phone_number, message)
    return super if message.content_attributes['catalog_items'].blank?

    response = HTTParty.post(
      "#{phone_id_path(CATALOG_API_VERSION)}/messages",
      headers: api_headers,
      body: { messaging_product: 'whatsapp', **recipient_params(phone_number), type: 'interactive',
              interactive: catalog_interactive(message) }.to_json
    )
    process_response(response, message)
  end

  private

  def catalog_interactive(message)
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

  def catalog_sections(items)
    groups = items.group_by { |item| item['category'].presence || I18n.t('catalog.whatsapp.other_section') }
    groups = { I18n.t('catalog.whatsapp.products_header') => items } if groups.size > MAX_SECTIONS

    groups.map do |title, section_items|
      { title: title.truncate(SECTION_TITLE_LIMIT), product_items: section_items.map { |item| { product_retailer_id: item['sku'] } } }
    end
  end
end
