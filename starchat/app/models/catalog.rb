module Catalog
  # Prices are stored without currency; the catalog sells in Brazilian reais.
  CURRENCY = 'BRL'.freeze

  def self.format_price(value)
    ActiveSupport::NumberHelper.number_to_currency(value, unit: 'R$ ', separator: ',', delimiter: '.')
  end

  # The Meta catalog connected to a WhatsApp Cloud inbox, or nil when the inbox can't send catalog messages.
  def self.whatsapp_catalog_id(inbox)
    channel = inbox&.channel
    return unless channel.is_a?(Channel::Whatsapp) && channel.provider == 'whatsapp_cloud'

    channel.provider_config['catalog_id'].presence
  end
end
