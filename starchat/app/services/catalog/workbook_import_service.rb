# Imports a catalog spreadsheet (see Catalog::Workbook): each catalog tab it has, in
# order. A CSV, or a workbook whose tabs have other names, is read as products, as the
# first import did. Records are matched so the same file can be imported again:
# categories by path, brands and freight tables by name, products by reference or SKU and
# rules by id. The CEP ranges of a freight table in the file replace the ones it had.
#
# Returns the rows that failed, each with its tab and the error.
class Catalog::WorkbookImportService
  TRUE_VALUES = %w[true 1 yes y sim s].freeze
  BYTE_ORDER_MARK = "\uFEFF".freeze

  pattr_initialize [:account!, :path!, :extension!]

  def perform
    sheets = read_sheets
    Catalog::Workbook::SHEETS.keys.flat_map do |key|
      rows = sheets[key]
      rows ? import_sheet(key, rows).map { |row| row.merge('sheet' => Catalog::Workbook.sheet_name(key, account.locale)) } : []
    end
  end

  def total_rows
    @total_rows ||= read_sheets.values.sum(&:size)
  end

  private

  def read_sheets
    @read_sheets ||= begin
      book = Roo::Spreadsheet.open(path, extension: extension)
      sheets = book.sheets.each_with_object({}) do |name, found|
        key = Catalog::Workbook.sheet_key(name)
        next unless key
        raise ArgumentError, I18n.t('errors.catalog.import.duplicate_sheet', sheet: name) if found.key?(key)

        found[key] = rows_of(book.sheet(name))
      end
      sheets.presence || { 'products' => rows_of(book.sheet(0)) }
    ensure
      book&.close
    end
  end

  def rows_of(sheet)
    return [] if sheet.last_row.to_i < 2

    headers = sheet.row(1).map { |header| header.to_s.delete_prefix(BYTE_ORDER_MARK).strip.downcase }
    named_headers = headers.compact_blank
    raise ArgumentError, I18n.t('errors.catalog.import.duplicate_column') if named_headers.uniq.size != named_headers.size

    (2..sheet.last_row).map { |index| headers.zip(sheet.row(index).map { |value| cell(value) }).to_h }
                       .reject { |row| row.values.all?(&:blank?) }
  end

  # Spreadsheets give whole numbers as floats ("10.0") and dates as dates.
  def cell(value)
    value = value.to_i if value.is_a?(Float) && value == value.floor
    value&.to_s&.strip
  end

  def import_sheet(key, rows)
    case key
    when 'products', 'services'
      groups = rows.group_by { |row| row['reference'].presence || "sku:#{row['sku']}" }.values
      import_grouped(groups) { |group| upsert_product(group, service: key == 'services') }
    when 'freight_ranges'
      import_grouped(rows.group_by { |row| row['table'].to_s.strip }.values) { |group| import_ranges(group) }
    else
      import_grouped(rows.zip) { |(row)| send("import_#{key.singularize}", row) }
    end
  end

  def upsert_product(rows, service:)
    Catalog::ProductUpsertService.new(account: account, attributes: product_payload(rows, service: service)).perform
  end

  # Each group imports on its own: a failing group is reported and the others go on.
  def import_grouped(groups)
    groups.flat_map do |group|
      ActiveRecord::Base.transaction { yield group }
      []
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound, ActiveRecord::RecordNotDestroyed, ArgumentError => e
      group.map { |row| row.merge('errors' => e.message) }
    end
  end

  def import_category(row)
    category = Catalog::Category.find_or_create_by_path!(account, row['path'].to_s)
    raise ArgumentError, 'path is required' unless category

    category.update!(present(row, 'description', 'position').merge(booleans(row, 'active')))
  end

  def import_brand(row)
    name = row['name'].to_s.strip
    brand = account.catalog_brands.where('LOWER(name) = ?', name.downcase).first || account.catalog_brands.new(name: name)
    brand.update!(booleans(row, 'active'))
  end

  def import_rule(row)
    # An id from another account's export is a new rule here.
    rule = (account.catalog_rules.find_by(id: row['id']) if row['id'].present?) || account.catalog_rules.new
    attributes = present(row, 'kind', 'scope', 'position').merge(booleans(row, 'active'))
    %w[price_min price_max price].each { |column| attributes[column] = decimal(row[column]) if row.key?(column) }
    attributes['suggested_product'] = product_by_code!(row['offered']) if row['offered'].present?
    attributes['categories'] = categories_by_path(row['categories']) if row.key?('categories')
    attributes['products'] = list(row['products']).map { |code| product_by_code!(code) } if row.key?('products')
    rule.update!(attributes)
  end

  def import_freight_table(row)
    name = row['name'].to_s.strip
    table = account.catalog_freight_tables.where('LOWER(name) = ?', name.downcase).first || account.catalog_freight_tables.new(name: name)
    attributes = present(row, 'kind', 'lead_days', 'origin_zip', 'position').merge(booleans(row, 'active'))
    %w[price_per_km fixed_fee min_value max_distance_km].each { |column| attributes[column] = decimal(row[column]) if row.key?(column) }
    table.update!(attributes)
  end

  def import_ranges(rows)
    name = rows.first['table'].to_s.strip
    table = account.catalog_freight_tables.where('LOWER(name) = ?', name.downcase).first!
    table.zip_ranges.destroy_all
    rows.each do |row|
      table.zip_ranges.create!(zip_start: row['zip_start'], zip_end: row['zip_end'], value: decimal(row['value']),
                               lead_days: row['lead_days'].presence, label: row['label'])
    end
  end

  def product_payload(rows, service:)
    first = rows.first
    columns = { 'reference' => 'reference', 'name' => 'name', 'sale_method' => 'sale_method', 'unit' => 'unit',
                'description' => 'description', 'category' => 'category', 'brand' => 'brand' }
    payload = columns.select { |column, _attribute| first.key?(column) }.to_h { |column, attribute| [attribute, first[column]] }
    product_type = first['type'].presence || ('service' if service)
    payload['product_type'] = product_type if product_type
    payload.merge!(booleans(first, 'track_stock', 'active'))
    payload['kit_components'] = kit_components(first['kit_components']) if first['kit_components'].present?
    payload['image_urls'] = rows.flat_map { |row| list(row['image_urls']) }.uniq
    payload['variants'] = rows.map { |row| variant_payload(row) }
    payload
  end

  def variant_payload(row)
    variant = { 'sku' => row['sku'], 'price' => decimal(row['price']) }
    variant['name'] = row['variant_name'].presence if row.key?('variant_name')
    variant['options'] = options(row['options']) if row.key?('options')
    variant['promotional_price'] = decimal(row['promotional_price']) if row.key?('promotional_price')
    variant['stock_quantity'] = decimal(row['stock_quantity']) || 0 if row.key?('stock_quantity')
    variant['active'] = boolean(row['variant_active']) if row['variant_active'].present?
    variant.merge(commerce_columns(row))
  end

  # Only the columns the file has; an empty cell clears the value.
  def commerce_columns(row)
    row.slice(*Catalog::Variant::COMMERCE_ATTRIBUTES).to_h do |column, value|
      case column
      when 'barcode' then [column, value.presence]
      when 'backorder' then [column, boolean(value)]
      when 'promotion_starts_at', 'promotion_ends_at' then [column, value.present? ? Time.zone.parse(value.to_s) : nil]
      else [column, decimal(value)]
      end
    end
  end

  def categories_by_path(value)
    list(value).map { |path| Catalog::Category.find_or_create_by_path!(account, path) }
  end

  # A product by its reference or the SKU of one of its variants.
  def product_by_code!(code)
    code = code.to_s.strip
    account.catalog_products.find_by(reference: code) || Catalog::Variant.find_by!(account_id: account.id, sku: code).product
  end

  # "Color=Blue;Size=M"
  def options(value)
    list(value).to_h { |pair| pair.split('=', 2).map(&:strip) }.reject { |key, option| key.blank? || option.blank? }
  end

  # "SKU-1:2;SKU-2"
  def kit_components(value)
    list(value).map do |entry|
      sku, quantity = entry.split(':', 2).map(&:strip)
      { 'sku' => sku, 'quantity' => decimal(quantity) || 1 }
    end
  end

  def present(row, *columns)
    columns.select { |column| row[column].present? }.index_with { |column| row[column] }
  end

  def booleans(row, *columns)
    columns.select { |column| row[column].present? }.index_with { |column| boolean(row[column]) }
  end

  def list(value)
    value.to_s.split(Catalog::Workbook::LIST_SEPARATOR).map(&:strip).compact_blank
  end

  def boolean(value)
    TRUE_VALUES.include?(value.to_s.strip.downcase)
  end

  # Accepts "1234.56" and the Brazilian "1.234,56".
  def decimal(value)
    return if value.blank?

    normalized = value.include?(',') ? value.delete('.').tr(',', '.') : value
    BigDecimal(normalized)
  end
end
