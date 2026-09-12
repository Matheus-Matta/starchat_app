class Contacts::ExportCsvService < Contacts::BaseExportService
  def generate
    bom = "\xEF\xBB\xBF"
    csv_data = CSVSafe.generate do |csv|
      csv << headers
      rows.each { |row| csv << row }
    end
    "#{bom}#{csv_data}"
  end
end
