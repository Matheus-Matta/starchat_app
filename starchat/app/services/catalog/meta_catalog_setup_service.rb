# Connects a WhatsApp Cloud inbox to a Meta catalog: the one already connected to its
# WhatsApp Business account, or a new one created in the owning business. Then shows the
# catalog and the cart on the number, so customers can browse and order inside WhatsApp.
class Catalog::MetaCatalogSetupService
  pattr_initialize [:inbox!]

  def perform
    catalog_id = connected_catalog_id || create_catalog
    request(:post, "#{phone_number_id}/whatsapp_commerce_settings", is_catalog_visible: true, is_cart_enabled: true)

    channel.provider_config = channel.provider_config.merge('catalog_id' => catalog_id)
    # Saved without validation: provider config validation calls Meta to check the credentials.
    channel.save!(validate: false)
    Catalog::MetaCatalogSyncJob.perform_later(inbox.account, inbox)
    catalog_id
  end

  # Stops sending products and catalog messages from the inbox; the catalog stays at Meta.
  def disconnect
    channel.provider_config = channel.provider_config.except('catalog_id', 'catalog_sync')
    channel.save!(validate: false)
  end

  private

  def connected_catalog_id
    request(:get, "#{business_account_id}/product_catalogs")['data'].first&.dig('id')
  end

  def create_catalog
    business_id = request(:get, business_account_id, fields: 'owner_business_info').dig('owner_business_info', 'id')
    catalog_id = request(:post, "#{business_id}/owned_product_catalogs", name: inbox.name, vertical: 'commerce')['id']
    request(:post, "#{business_account_id}/product_catalogs", catalog_id: catalog_id)
    catalog_id
  end

  def request(method, path, params = {})
    options = { headers: { 'Authorization' => "Bearer #{channel.template_access_token}" } }
    options[method == :get ? :query : :body] = params
    response = HTTParty.public_send(method, "#{api_base}/#{path}", options)
    return response.parsed_response if response.success?

    message = response.parsed_response.is_a?(Hash) ? response.parsed_response.dig('error', 'message') : response.body
    raise Catalog::MetaCatalogSyncService::Error, message
  end

  def channel
    inbox.channel
  end

  def business_account_id
    channel.provider_config.fetch('business_account_id')
  end

  def phone_number_id
    channel.provider_config.fetch('phone_number_id')
  end

  def api_base
    "#{ENV.fetch('WHATSAPP_CLOUD_BASE_URL', 'https://graph.facebook.com')}/#{GlobalConfigService.load('WHATSAPP_API_VERSION', 'v22.0')}"
  end
end
