require 'csv'

# The catalog sales report: administrators only, as the other reports of the account.
class Api::V1::Accounts::Catalog::SalesReportsController < Api::V1::Accounts::Catalog::BaseController
  REPORT_PARAMS = %i[since until timezone seller_id inbox_id team_id source payment_method category_id].freeze
  EXPORT_COLUMNS = %w[number created_at status payment_status fulfillment_status source seller inbox customer document city
                      items subtotal discount freight total paid payment_method pay_on_delivery].freeze

  before_action :check_admin_authorization?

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
    zone = ActiveSupport::TimeZone[params[:timezone].to_s] || Time.zone
    csv = CSV.generate do |rows|
      rows << EXPORT_COLUMNS.map { |column| I18n.t("catalog.sales_report.columns.#{column}") }
      orders.each { |order| rows << export_row(order, zone) }
    end
    render plain: csv, content_type: 'text/csv'
  end

  private

  def report
    @report ||= Catalog::SalesReportService.new(account: Current.account, params: params.permit(REPORT_PARAMS).to_h.symbolize_keys)
  end

  def export_row(order, zone)
    address = order.delivery_address || {}
    [order.number, order.created_at.in_time_zone(zone).strftime('%Y-%m-%d %H:%M'), value(:status, order.status),
     value(:payment_status, order.payment_status), value(:fulfillment_status, order.fulfillment_status), value(:source, order.source),
     order.seller&.name, order.inbox&.name, order.customer_name, order.customer_document,
     [address['city'], address['state']].compact.join('/').presence, order.items.sum(&:quantity), order.subtotal, order.discount,
     order.freight_value, order.total, order.paid_amount, order.payment_method && value(:payment_method, order.payment_method),
     value(:boolean, order.pay_on_delivery.to_s)]
  end

  def value(group, key)
    I18n.t("catalog.sales_report.values.#{group}.#{key}")
  end
end
