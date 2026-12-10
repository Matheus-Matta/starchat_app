# Pushes the catalog to the Meta catalog of a WhatsApp Cloud inbox, one item per
# variant with the SKU as retailer id. Meta needs an image for every item, so variants
# whose product has no image stay out and are reported back.
class Catalog::MetaCatalogSyncService
  BATCH_SIZE = 1000
  REQUEST_TIMEOUT = 15
  SKU_PLACEHOLDER = '{sku}'.freeze

  class Error < StandardError; end

  pattr_initialize [:inbox!]

  def perform
    target_catalog_id = catalog_id
    variants = inbox.account.catalog_variants.includes(
      image_attachment: :blob, product: [:brand, { images_attachments: :blob, kit_components: :variant }]
    )
    sellable, unsellable = variants.partition { |variant| variant.active && variant.product.active }
    with_image, without_image = sellable.map { |variant| [variant, image_url(variant)] }.partition { |_variant, url| url.present? }

    requests = with_image.map { |variant, url| { method: 'UPDATE', data: item_data(variant, url) } } +
               unsellable.map { |variant| { method: 'DELETE', data: { id: variant.sku } } }
    requests.each_slice(BATCH_SIZE) { |batch| post_batch(target_catalog_id, batch) }

    record_result(target_catalog_id, synced: with_image.size, skipped_without_image: without_image.map { |variant, _url| variant.sku })
  rescue Error => e
    record_result(target_catalog_id, error: e.message)
    raise
  end

  def delete(skus)
    target_catalog_id = catalog_id
    skus.each_slice(BATCH_SIZE) { |batch| post_batch(target_catalog_id, batch.map { |sku| { method: 'DELETE', data: { id: sku } } }) }
  end

  private

  def item_data(variant, url)
    product = variant.product
    {
      id: variant.sku,
      title: variant.display_name,
      description: ActionController::Base.helpers.strip_tags(product.description).presence || product.name,
      availability: available?(variant) ? 'in stock' : 'out of stock',
      condition: 'new',
      price: meta_price(variant.price),
      sale_price: variant.promotional_price && meta_price(variant.promotional_price),
      sale_price_effective_date: promotion_period(variant),
      brand: product.brand&.name || inbox.account.name,
      image_link: url,
      link: product_link(variant, url),
      item_group_id: product.variable? ? "product-#{product.id}" : nil
    }.compact
  end

  # Meta requires a link per item: the inbox product URL template, or the item image
  # when the business has no storefront.
  def product_link(variant, url)
    template = inbox.channel.provider_config['catalog_product_url'].presence
    template ? template.gsub(SKU_PLACEHOLDER, ERB::Util.url_encode(variant.sku)) : url
  end

  def available?(variant)
    quantity = variant.available_quantity
    quantity.nil? || quantity.positive?
  end

  # Meta switches the sale price on and off by itself inside this period; an open end holds for a decade.
  def promotion_period(variant)
    return unless variant.promotional_price && (variant.promotion_starts_at || variant.promotion_ends_at)

    starts = variant.promotion_starts_at || variant.created_at
    ends = variant.promotion_ends_at || 10.years.from_now
    "#{starts.iso8601}/#{ends.iso8601}"
  end

  def meta_price(value)
    format('%<value>.2f %<currency>s', value: value, currency: Catalog::CURRENCY)
  end

  def image_url(variant)
    attachment = variant.display_image
    Rails.application.routes.url_helpers.rails_blob_url(attachment) if attachment
  end

  def post_batch(target_catalog_id, requests)
    response = HTTParty.post(
      "#{api_base}/#{target_catalog_id}/items_batch",
      timeout: REQUEST_TIMEOUT,
      headers: { 'Authorization' => "Bearer #{inbox.channel.template_access_token}", 'Content-Type' => 'application/json' },
      body: { item_type: 'PRODUCT_ITEM', allow_upsert: true, requests: requests }.to_json
    )
    return if response.success?

    message = response.parsed_response.dig('error', 'message') if response.parsed_response.is_a?(Hash)
    raise Error, message.presence || response.body
  rescue Timeout::Error, SocketError, Errno::ECONNREFUSED, Errno::ECONNRESET, OpenSSL::SSL::SSLError => e
    raise Error, e.message
  end

  def record_result(target_catalog_id, result)
    return unless target_catalog_id

    channel = inbox.channel
    channel.with_lock do
      next unless Catalog.whatsapp_catalog_id(inbox) == target_catalog_id

      channel.provider_config = channel.provider_config.merge('catalog_sync' => result.merge(at: Time.current.iso8601))
      # Saved without validation: provider config validation calls Meta to check the credentials.
      channel.save!(validate: false)
    end
  end

  def catalog_id
    Catalog.whatsapp_catalog_id(inbox) || raise(Error, I18n.t('catalog.whatsapp.catalog_not_configured'))
  end

  def api_base
    "#{ENV.fetch('WHATSAPP_CLOUD_BASE_URL', 'https://graph.facebook.com')}/#{GlobalConfigService.load('WHATSAPP_API_VERSION', 'v22.0')}"
  end
end
