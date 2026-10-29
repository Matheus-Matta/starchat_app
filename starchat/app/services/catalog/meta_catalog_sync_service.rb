# Pushes the catalog to the Meta catalog of a WhatsApp Cloud inbox, one item per
# variant with the SKU as retailer id. Meta needs an image for every item, so variants
# whose product has no image stay out and are reported back.
class Catalog::MetaCatalogSyncService
  BATCH_SIZE = 1000
  SKU_PLACEHOLDER = '{sku}'.freeze

  class Error < StandardError; end

  pattr_initialize [:inbox!]

  def perform
    variants = inbox.account.catalog_variants.includes(:image_attachment, product: [:brand, { images_attachments: :blob }])
    sellable, unsellable = variants.partition { |variant| variant.active && variant.product.active }
    with_image, without_image = sellable.partition { |variant| image_url(variant) }

    requests = with_image.map { |variant| { method: 'UPDATE', data: item_data(variant) } } +
               unsellable.map { |variant| { method: 'DELETE', data: { id: variant.sku } } }
    requests.each_slice(BATCH_SIZE) { |batch| post_batch(batch) }

    record_result(synced: with_image.size, skipped_without_image: without_image.map(&:sku))
  rescue Error => e
    record_result(error: e.message)
    raise
  end

  def delete(skus)
    skus.each_slice(BATCH_SIZE) { |batch| post_batch(batch.map { |sku| { method: 'DELETE', data: { id: sku } } }) }
  end

  private

  def item_data(variant)
    product = variant.product
    {
      id: variant.sku,
      title: variant.display_name,
      description: ActionController::Base.helpers.strip_tags(product.description).presence || product.name,
      availability: available?(variant) ? 'in stock' : 'out of stock',
      condition: 'new',
      price: meta_price(variant.price),
      sale_price: variant.promotional_price && meta_price(variant.promotional_price),
      brand: product.brand&.name || inbox.account.name,
      image_link: image_url(variant),
      link: product_link(variant),
      item_group_id: product.variable? ? "product-#{product.id}" : nil
    }.compact
  end

  # Meta requires a link per item: the inbox product URL template, or the item image
  # when the business has no storefront.
  def product_link(variant)
    template = inbox.channel.provider_config['catalog_product_url'].presence
    template ? template.gsub(SKU_PLACEHOLDER, ERB::Util.url_encode(variant.sku)) : image_url(variant)
  end

  def available?(variant)
    !variant.product.keeps_stock? || variant.stock_quantity.positive?
  end

  def meta_price(value)
    format('%<value>.2f %<currency>s', value: value, currency: Catalog::CURRENCY)
  end

  def image_url(variant)
    attachment = variant.image.attached? ? variant.image : variant.product.images.first
    Rails.application.routes.url_helpers.rails_blob_url(attachment) if attachment
  end

  def post_batch(requests)
    response = HTTParty.post(
      "#{api_base}/#{catalog_id}/items_batch",
      headers: { 'Authorization' => "Bearer #{inbox.channel.provider_config['api_key']}", 'Content-Type' => 'application/json' },
      body: { item_type: 'PRODUCT_ITEM', allow_upsert: true, requests: requests }.to_json
    )
    return if response.success?

    raise Error, response.parsed_response.is_a?(Hash) ? response.parsed_response.dig('error', 'message') : response.body
  end

  def record_result(result)
    channel = inbox.channel
    channel.provider_config = channel.provider_config.merge('catalog_sync' => result.merge(at: Time.current.iso8601))
    # Saved without validation: provider config validation calls Meta to check the credentials.
    channel.save!(validate: false)
  end

  def catalog_id
    Catalog.whatsapp_catalog_id(inbox) || raise(Error, I18n.t('catalog.whatsapp.catalog_not_configured'))
  end

  def api_base
    "#{ENV.fetch('WHATSAPP_CLOUD_BASE_URL', 'https://graph.facebook.com')}/#{GlobalConfigService.load('WHATSAPP_API_VERSION', 'v22.0')}"
  end
end
