require 'csv'

# The catalog sales report: administrators only, as the other reports of the account.
class Api::V1::Accounts::Catalog::SalesReportsController < Api::V1::Accounts::Catalog::BaseController
  REPORT_PARAMS = %i[timezone seller_id inbox_id team_id source payment_method category_id].freeze
  VALID_TIMESTAMPS = (Time.utc(1).to_i...Time.utc(10_000).to_i)
  EXPORT_COLUMNS = %w[number created_at status payment_status fulfillment_status source seller inbox customer document city
                      items subtotal discount freight total paid payment_method pay_on_delivery].freeze
  # A spreadsheet runs a cell starting like this as a formula; customer names come from the customers themselves.
  FORMULA_START = /\A[=+\-@\t\r]/

  before_action :check_admin_authorization?
  before_action :validate_period

  def show
    render json: report.perform
  end

  # One breakdown whole, for the page that lists all of its rows.
  def breakdown
    return head :bad_request unless Catalog::SalesReportService::BREAKDOWNS.include?(params[:name])

    render json: { rows: report.rows(params[:name]) }
  end

  # Every order of the filtered period, cancelled ones included, one line each.
  def export
    orders = report.orders.includes(:seller, :inbox, :items).order(:created_at)
    zone = ActiveSupport::TimeZone[params[:timezone].to_s] || ActiveSupport::TimeZone['UTC']
    csv = CSV.generate do |rows|
      rows << EXPORT_COLUMNS.map { |column| I18n.t("catalog.sales_report.columns.#{column}") }
      orders.each { |order| rows << export_row(order, zone).map { |cell| cell.is_a?(String) && cell.match?(FORMULA_START) ? "'#{cell}" : cell } }
    end
    render plain: csv, content_type: 'text/csv'
  end

  private

  def validate_period
    from, to = %i[since until].map { |key| Integer(params[key].to_s, 10, exception: false) }
    return head :bad_request unless VALID_TIMESTAMPS.cover?(from) && VALID_TIMESTAMPS.cover?(to) && from <= to

    # The API takes whole seconds, including every fractional timestamp in the final second.
    @period = Time.at(from).utc...Time.at(to + 1).utc
  end

  def report
    @report ||= Catalog::SalesReportService.new(account: Current.account, period: @period, params: params.permit(REPORT_PARAMS).to_h.symbolize_keys)
  end

  def export_row(order, zone)
    address = order.delivery_address || {}
    [order.number, order.created_at.in_time_zone(zone).strftime('%Y-%m-%d %H:%M'), value(:status, order.status),
     value(:payment_status, order.payment_status), value(:fulfillment_status, order.fulfillment_status), value(:source, order.source),
     order.seller&.name, order.inbox&.name, order.customer_name,
     order.customer_document && Catalog::Document.format(order.customer_document),
     [address['city'], address['state']].compact.join('/').presence, order.items.sum(&:quantity), order.subtotal, order.discount,
     order.freight_value, order.total, order.paid_amount, order.payment_method && value(:payment_method, order.payment_method),
     value(:boolean, order.pay_on_delivery.to_s)]
  end

  def value(group, key)
    I18n.t("catalog.sales_report.values.#{group}.#{key}")
  end
end
