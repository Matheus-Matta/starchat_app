# Imports a products spreadsheet (CSV or XLSX), one row per variant. Rows sharing a
# reference make up one product; a row without reference is a product of its own.
class Catalog::ImportJob < ApplicationJob
  queue_as :low

  LIST_SEPARATOR = ';'.freeze
  BYTE_ORDER_MARK = "\uFEFF".freeze
  TRUE_VALUES = %w[true 1 yes y sim s].freeze
  PRODUCT_COLUMNS = {
    'reference' => 'reference', 'name' => 'name', 'type' => 'product_type', 'sale_method' => 'sale_method', 'unit' => 'unit',
    'description' => 'description', 'category' => 'category', 'brand' => 'brand'
  }.freeze
  BOOLEAN_COLUMNS = %w[track_stock active].freeze

  def perform(data_import)
    data_import.update!(status: :processing)
    rows = read_rows(data_import)
    failed_rows = rows.group_by { |row| row['reference'].presence || "sku:#{row['sku']}" }.values.flat_map do |group|
      import_group(data_import.account, group)
    end

    data_import.update!(status: failed_rows.empty? ? :completed : :completed_with_errors,
                        total_records: rows.size, processed_records: rows.size - failed_rows.size)
    attach_failed_rows(data_import, failed_rows) if failed_rows.any?
  rescue CSV::MalformedCSVError, Roo::Error => e
    data_import.update!(status: :failed, processing_errors: e.message)
  end

  private

  def read_rows(data_import)
    data_import.import_file.open do |file|
      extension = data_import.import_file.filename.extension_without_delimiter.downcase.to_sym
      sheet = Roo::Spreadsheet.open(file.path, extension: extension)
      headers = sheet.row(1).map { |header| header.to_s.delete_prefix(BYTE_ORDER_MARK).strip.downcase }
      (2..sheet.last_row).map { |index| headers.zip(sheet.row(index).map { |value| value&.to_s&.strip }).to_h }
                         .reject { |row| row.values.all?(&:blank?) }
    end
  end

  def import_group(account, rows)
    Catalog::ProductUpsertService.new(account: account, attributes: product_payload(rows)).perform
    []
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound, ArgumentError => e
    rows.map { |row| row.merge('errors' => e.message) }
  end

  def product_payload(rows)
    first = rows.first
    payload = PRODUCT_COLUMNS.filter_map { |column, attribute| [attribute, first[column]] if first.key?(column) }.to_h
    BOOLEAN_COLUMNS.each { |column| payload[column] = boolean(first[column]) if first[column].present? }
    payload['kit_components'] = kit_components(first['kit_components']) if first['kit_components'].present?
    payload['image_urls'] = rows.flat_map { |row| list(row['image_urls']) }.uniq
    payload['variants'] = rows.map { |row| variant_payload(row) }
    payload
  end

  def variant_payload(row)
    {
      'sku' => row['sku'], 'name' => row['variant_name'].presence, 'options' => options(row['options']),
      'price' => decimal(row['price']), 'promotional_price' => decimal(row['promotional_price']),
      'stock_quantity' => decimal(row['stock_quantity']) || 0
    }.tap { |variant| variant['active'] = boolean(row['variant_active']) if row['variant_active'].present? }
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

  def list(value)
    value.to_s.split(LIST_SEPARATOR).map(&:strip).compact_blank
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

  def attach_failed_rows(data_import, failed_rows)
    headers = failed_rows.flat_map(&:keys).uniq
    csv = CSV.generate do |output|
      output << headers
      failed_rows.each { |row| output << row.values_at(*headers) }
    end
    data_import.failed_records.attach(io: StringIO.new(csv), filename: "#{Time.zone.today.strftime('%Y%m%d')}_catalog_products_errors.csv",
                                      content_type: 'text/csv')
  end
end
