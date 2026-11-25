module Catalog
  # Prices are stored without currency; the catalog sells in Brazilian reais.
  CURRENCY = 'BRL'.freeze
  ZIP_FORMAT = /\A\d{8}\z/

  # A CEP as its 8 digits, however it was typed ("01001-000" becomes "01001000").
  def self.normalize_zip(value)
    value.to_s.gsub(/\D/, '').presence
  end

  def self.format_price(value)
    ActiveSupport::NumberHelper.number_to_currency(value, unit: 'R$ ', separator: ',', delimiter: '.')
  end

  # "Rua A, 10 - Apto 2 - Centro, São Paulo/SP - CEP 01001-000"
  def self.format_address(address)
    street = [address['street'], address['number']].compact_blank.join(', ')
    place = [address['city'], address['state']].compact_blank.join('/')
    zip = address['zip_code'].to_s.sub(/\A(\d{5})(\d{3})\z/, '\1-\2')
    [street, address['complement'], address['district'], place].compact_blank.join(' - ').then { |text| "#{text} - CEP #{zip}" }
  end

  # Cosmos sells only on WhatsApp Cloud: the sale runs on its buttons, lists and link buttons.
  def self.sales_channel?(inbox)
    channel = inbox&.channel
    channel.is_a?(Channel::Whatsapp) && channel.provider == 'whatsapp_cloud'
  end

  # The Meta catalog connected to a WhatsApp Cloud inbox, or nil when the inbox can't send catalog messages.
  def self.whatsapp_catalog_id(inbox)
    return unless sales_channel?(inbox)

    inbox.channel.provider_config['catalog_id'].presence
  end
end
