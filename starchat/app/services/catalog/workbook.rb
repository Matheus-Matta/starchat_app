# The catalog spreadsheet: one tab per kind of record, in the order they import, so a
# product finds its category and a CEP range its freight table. The export writes the
# same tabs and columns the import reads, to edit the file and upload it back.
module Catalog::Workbook
  # Tab key => the names it is recognized by.
  SHEETS = {
    'categories' => %w[Categorias Categories],
    'brands' => %w[Marcas Brands],
    'products' => %w[Produtos Products],
    'services' => %w[Serviços Services],
    'rules' => %w[Regras Rules],
    'freight_tables' => %w[Frete Freight],
    'freight_ranges' => ['Faixas de frete', 'Freight ranges']
  }.freeze
  PRODUCT_COLUMNS = %w[reference name type sale_method unit description category brand track_stock active kit_components image_urls
                       sku variant_name options price promotional_price stock_quantity variant_active
                       compare_at_price cost promotion_starts_at promotion_ends_at barcode weight length width height backorder
                       min_stock].freeze
  COLUMNS = {
    'categories' => %w[path description position active],
    'brands' => %w[name active],
    'products' => PRODUCT_COLUMNS,
    'services' => PRODUCT_COLUMNS,
    'rules' => %w[id kind scope offered categories products price_min price_max price position active],
    'freight_tables' => %w[name kind lead_days origin_zip price_per_km fixed_fee min_value max_distance_km position active],
    'freight_ranges' => %w[table zip_start zip_end value lead_days label]
  }.freeze
  LIST_SEPARATOR = ';'.freeze

  module_function

  # The tab key of a sheet name, or nil when it isn't one of the catalog tabs.
  def sheet_key(name)
    normalized = I18n.transliterate(name.to_s.strip).downcase
    SHEETS.find { |_key, names| names.any? { |known| I18n.transliterate(known).downcase == normalized } }&.first
  end

  # The name a tab gets in an exported file, in the account language.
  def sheet_name(key, locale)
    locale.to_s.start_with?('pt') ? SHEETS[key].first : SHEETS[key].last
  end
end
