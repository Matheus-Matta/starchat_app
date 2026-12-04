class Cosmos::Tools::LookupZipTool < Cosmos::Tools::CatalogBaseTool
  read_only!

  description 'Find the street, district, city and state of a CEP, so the customer only adds the number and complement'
  parameter :zip_code, type: 'string', description: 'The CEP the customer gave'

  def perform(_tool_context, zip_code:)
    address = Catalog::ZipLookupService.new(zip_code: zip_code).perform
    return 'CEP not found: ask the customer to check it, or for the street, district and city' unless address

    address.slice('zip_code', 'street', 'district', 'city', 'state').to_json
  end
end
