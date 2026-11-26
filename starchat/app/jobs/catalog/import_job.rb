# Imports a catalog spreadsheet uploaded in the catalog (see Catalog::WorkbookImportService)
# and keeps the rows that failed, with why, for the admin to fix and upload again.
class Catalog::ImportJob < ApplicationJob
  queue_as :low

  def perform(data_import)
    data_import.reload
    return if data_import.completed? || data_import.completed_with_errors?

    data_import.update!(status: :processing)
    failed_rows, total = import(data_import)
    attach_failed_rows(data_import, failed_rows) if failed_rows.any?

    data_import.update!(status: failed_rows.empty? ? :completed : :completed_with_errors,
                        total_records: total, processed_records: total - failed_rows.size)
  rescue CSV::MalformedCSVError, Roo::Error, ArgumentError, Zip::Error => e
    data_import.update!(status: :failed, processing_errors: e.message)
  end

  private

  def import(data_import)
    data_import.import_file.open do |file|
      extension = data_import.import_file.filename.extension_without_delimiter.downcase.to_sym
      service = Catalog::WorkbookImportService.new(account: data_import.account, path: file.path, extension: extension)
      [service.perform, service.total_rows]
    end
  end

  def attach_failed_rows(data_import, failed_rows)
    headers = failed_rows.flat_map(&:keys).uniq
    csv = CSV.generate do |output|
      output << headers
      failed_rows.each { |row| output << row.values_at(*headers) }
    end
    data_import.failed_records.attach(io: StringIO.new(csv), filename: "#{Time.zone.today.strftime('%Y%m%d')}_catalog_errors.csv",
                                      content_type: 'text/csv')
  end
end
