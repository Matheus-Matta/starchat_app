# The whole catalog as a spreadsheet the import reads back.
class Api::V1::Accounts::Catalog::ExportsController < Api::V1::Accounts::Catalog::BaseController
  XLSX_TYPE = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'.freeze

  def show
    send_data Catalog::WorkbookExportService.new(account: Current.account).perform,
              filename: "catalog-#{Time.zone.today.iso8601}.xlsx", type: XLSX_TYPE, disposition: 'attachment'
  end
end
