# The address of a CEP, to fill in an address form or what the customer typed: from
# AwesomeAPI, or BrasilAPI when it doesn't know the CEP. Nil when neither does.
class Catalog::ZipLookupService
  SOURCES = {
    'awesomeapi' => 'https://cep.awesomeapi.com.br/json/%<zip>s',
    'brasilapi' => 'https://brasilapi.com.br/api/cep/v2/%<zip>s'
  }.freeze

  pattr_initialize [:zip_code!]

  def perform
    zip = Catalog.normalize_zip(zip_code)
    return unless zip&.match?(Catalog::ZIP_FORMAT)

    SOURCES.each do |source, url|
      address = address_from(source, Catalog::GeoClient.get_json(format(url, zip: zip)))
      return address.merge('zip_code' => zip) if address
    rescue Catalog::GeoClient::Error
      next
    end
    nil
  end

  private

  def address_from(source, data)
    fields = if source == 'awesomeapi'
               { 'street' => data['address'], 'district' => data['district'], 'city' => data['city'], 'state' => data['state'],
                 'city_ibge' => data['city_ibge'] }
             else
               { 'street' => data['street'], 'district' => data['neighborhood'], 'city' => data['city'], 'state' => data['state'] }
             end
    fields.compact_blank if fields['city'].present?
  end
end
