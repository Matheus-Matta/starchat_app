# Turns an uploaded XLSX, XLS or CSV document into text the FAQ generator reads. The model
# only reads PDFs as files, so a spreadsheet goes in as its rows, one line each.
class Cosmos::Documents::SpreadsheetTextService
  CONTENT_TYPES = {
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' => 'xlsx',
    'application/vnd.ms-excel' => 'xls',
    'text/csv' => 'csv'
  }.freeze
  CELL_SEPARATOR = ' | '.freeze

  def self.spreadsheet?(document)
    document.pdf_file.attached? && CONTENT_TYPES.key?(document.pdf_file.blob.content_type)
  end

  def initialize(document)
    @document = document
  end

  # The text, cut at what a document's content holds.
  def text
    @document.pdf_file.blob.open do |file|
      book = Roo::Spreadsheet.open(file.path, extension: CONTENT_TYPES.fetch(@document.pdf_file.blob.content_type))
      book.sheets.map { |name| sheet_text(name, book.sheet(name)) }.compact_blank.join("\n\n")
    end.truncate(Cosmos::Document::CONTENT_LIMIT, omission: '')
  end

  private

  def sheet_text(name, sheet)
    return if sheet.last_row.to_i.zero?

    rows = (sheet.first_row..sheet.last_row).filter_map do |index|
      cells = sheet.row(index).map { |value| cell(value) }
      cells.join(CELL_SEPARATOR) if cells.any?(&:present?)
    end
    ["## #{name}", *rows].join("\n") if rows.any?
  end

  # Spreadsheets give whole numbers as floats ("10.0").
  def cell(value)
    value = value.to_i if value.is_a?(Float) && value == value.floor
    value.to_s.strip
  end
end
