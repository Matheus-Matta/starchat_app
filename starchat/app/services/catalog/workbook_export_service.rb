# Writes the whole catalog as the spreadsheet the import reads (see Catalog::Workbook),
# so an admin can edit it in Excel and upload it back.
class Catalog::WorkbookExportService
  pattr_initialize [:account!]

  def perform
    package = Axlsx::Package.new
    Catalog::Workbook::COLUMNS.each do |key, columns|
      package.workbook.add_worksheet(name: Catalog::Workbook.sheet_name(key, account.locale)) do |sheet|
        sheet.add_row(columns, style: header_style(package))
        rows(key).each { |row| sheet.add_row(row.values_at(*columns).map { |value| cell(value) }, types: :string) }
      end
    end
    package.to_stream.read
  end

  private

  # Every cell is text, so Excel keeps a CEP's leading zero and a SKU as typed.
  def cell(value)
    return value.to_s('F') if value.is_a?(BigDecimal)

    value.respond_to?(:iso8601) ? value.iso8601 : value
  end

  def header_style(package)
    @header_style ||= package.workbook.styles.add_style(b: true)
  end

  def rows(key)
    case key
    when 'categories' then categories
    when 'brands' then account.catalog_brands.ordered.map { |brand| { 'name' => brand.name, 'active' => brand.active } }
    when 'products' then product_rows(account.catalog_products.goods)
    when 'services' then product_rows(account.catalog_products.services)
    when 'rules' then rules
    when 'freight_tables' then freight_tables
    when 'freight_ranges' then freight_ranges
    end
  end

  def categories
    account.catalog_categories.includes(:parent).sort_by(&:path).map do |category|
      { 'path' => category.path, 'description' => category.description, 'position' => category.position, 'active' => category.active }
    end
  end

  def product_rows(products)
    products.includes(:brand, { category: :parent }, { kit_components: :variant }, :variants).ordered.flat_map do |product|
      product_columns = {
        'reference' => product.reference, 'name' => product.name, 'type' => product.product_type, 'sale_method' => product.sale_method,
        'unit' => product.unit, 'description' => product.description, 'category' => product.category&.path, 'brand' => product.brand&.name,
        'track_stock' => product.track_stock, 'active' => product.active,
        'kit_components' => product.kit_components.map { |component| "#{component.variant.sku}:#{component.quantity.to_s('F')}" }
                                   .join(Catalog::Workbook::LIST_SEPARATOR).presence
      }
      product.variants.sort_by(&:position).map { |variant| product_columns.merge(variant_columns(variant)) }
    end
  end

  def variant_columns(variant)
    {
      'sku' => variant.sku, 'variant_name' => variant.name, 'price' => variant.price, 'promotional_price' => variant.promotional_price,
      'options' => variant.options.map { |key, value| "#{key}=#{value}" }.join(Catalog::Workbook::LIST_SEPARATOR).presence,
      'stock_quantity' => variant.stock_quantity, 'variant_active' => variant.active,
      **variant.slice(*Catalog::Variant::COMMERCE_ATTRIBUTES)
    }
  end

  def rules
    account.catalog_rules.includes(:categories, :products, suggested_product: :variants).order(:kind, :position).map do |rule|
      {
        'id' => rule.id, 'kind' => rule.kind, 'scope' => rule.scope, 'offered' => product_code(rule.suggested_product),
        'categories' => rule.categories.map(&:path).join(Catalog::Workbook::LIST_SEPARATOR).presence,
        'products' => rule.products.map { |product| product_code(product) }.join(Catalog::Workbook::LIST_SEPARATOR).presence,
        'price_min' => rule.price_min, 'price_max' => rule.price_max, 'price' => rule.price, 'position' => rule.position, 'active' => rule.active
      }
    end
  end

  def freight_tables
    account.catalog_freight_tables.ordered.map do |table|
      table.slice(*Catalog::Workbook::COLUMNS['freight_tables']).to_h
    end
  end

  def freight_ranges
    account.catalog_freight_tables.includes(:zip_ranges).ordered.flat_map do |table|
      table.zip_ranges.map { |range| range.slice('zip_start', 'zip_end', 'value', 'lead_days', 'label').to_h.merge('table' => table.name) }
    end
  end

  # How the spreadsheet names a product: its reference, or the SKU of its default variant.
  def product_code(product)
    product.reference.presence || product.default_variant&.sku
  end
end
