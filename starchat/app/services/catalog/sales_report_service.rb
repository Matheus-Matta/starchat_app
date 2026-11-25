# The sales of the catalog in a period, for the reports: totals and average ticket, then
# the same numbers by day, hour, seller, inbox, source, payment method, category, product,
# city and delivery. Cancelled orders stay out of the sales and are counted apart.
#
# Filters: since/until (unix), timezone, seller_id, inbox_id, team_id, source,
# payment_method and category_id (with its subcategories).
class Catalog::SalesReportService
  TOP_LIMIT = 20
  NO_VALUE = 'none'.freeze
  # The breakdowns that can be read whole, without TOP_LIMIT.
  BREAKDOWNS = %w[by_category top_products by_seller by_inbox by_payment_method received_by_method by_source by_status by_delivery
                  by_city].freeze

  pattr_initialize [:account!, :params!]

  def perform
    {
      summary: summary, cancelled: cancelled, carts: carts,
      by_day: by_day, by_hour: by_hour, by_seller: by_seller, by_inbox: by_inbox, by_source: by_source,
      by_payment_method: by_payment_method, received_by_method: received_by_method,
      by_category: by_category, top_products: top_products, by_status: by_status, by_city: by_city,
      by_delivery: by_delivery
    }
  end

  def rows(name)
    @full = true
    send(name)
  end

  # Every order of the period that passes the filters, cancelled ones included.
  def orders
    @orders ||= begin
      scope = account.catalog_orders.where(created_at: period)
      scope = scope.where(seller_id: params[:seller_id]) if params[:seller_id].present?
      scope = scope.where(inbox_id: params[:inbox_id]) if params[:inbox_id].present?
      scope = scope.where(source: params[:source]) if params[:source].present?
      scope = scope.where(payment_method: params[:payment_method]) if params[:payment_method].present?
      scope = scope.where(conversation_id: account.conversations.where(team_id: params[:team_id]).select(:id)) if params[:team_id].present?
      scope = scope.where(id: category_items.select(:order_id)) if params[:category_id].present?
      scope
    end
  end

  def sales
    @sales ||= orders.where.not(status: 'cancelled')
  end

  private

  def summary
    count, revenue, subtotal, discount, freight, paid, customers = sales.pick(
      Arel.sql('COUNT(*)'), Arel.sql('COALESCE(SUM(total), 0)'), Arel.sql('COALESCE(SUM(subtotal), 0)'),
      Arel.sql('COALESCE(SUM(discount), 0)'), Arel.sql('COALESCE(SUM(freight_value), 0)'), Arel.sql('COALESCE(SUM(paid_amount), 0)'),
      Arel.sql('COUNT(DISTINCT contact_id)')
    )
    units = Catalog::OrderItem.where(order_id: sales.select(:id)).sum(:quantity)
    { orders: count, revenue: revenue, average_ticket: average(revenue, count), subtotal: subtotal, discount: discount,
      freight: freight, paid: paid, balance_due: revenue - paid, customers: customers, units: units,
      units_per_order: count.zero? ? 0 : (units / count).round(2), revenue_per_customer: average(revenue, customers) }
  end

  def cancelled
    count, total = orders.where(status: 'cancelled').pick(Arel.sql('COUNT(*)'), Arel.sql('COALESCE(SUM(total), 0)'))
    { orders: count, revenue: total }
  end

  # Carts opened in the period and how many became orders.
  def carts
    scope = Catalog::Cart.where(account_id: account.id, created_at: period)
    scope = scope.where(inbox_id: params[:inbox_id]) if params[:inbox_id].present?
    scope = scope.where(source: params[:source]) if params[:source].present?
    total = scope.count
    ordered = account.catalog_orders.where(cart_id: scope.select(:id)).distinct.count(:cart_id)
    { total: total, ordered: ordered, conversion: total.zero? ? 0 : (ordered * 100.0 / total).round(1) }
  end

  def by_day
    day = "DATE(catalog_orders.created_at AT TIME ZONE 'UTC' AT TIME ZONE #{quoted_timezone})"
    sales.group(Arel.sql(day)).order(Arel.sql(day))
         .pluck(Arel.sql(day), Arel.sql('COUNT(*)'), Arel.sql('SUM(catalog_orders.total)'))
         .map { |date, count, revenue| { date: date.iso8601, orders: count, revenue: revenue, average_ticket: average(revenue, count) } }
  end

  def by_hour
    hour = "EXTRACT(HOUR FROM catalog_orders.created_at AT TIME ZONE 'UTC' AT TIME ZONE #{quoted_timezone})::int"
    counts = sales.group(Arel.sql(hour)).pluck(Arel.sql(hour), Arel.sql('COUNT(*)'), Arel.sql('SUM(catalog_orders.total)'))
                  .to_h { |value, count, revenue| [value, [count, revenue]] }
    (0..23).map { |value| { hour: value, orders: counts.dig(value, 0) || 0, revenue: counts.dig(value, 1) || 0 } }
  end

  def by_payment_method
    breakdown('catalog_orders.payment_method')
  end

  def by_source
    breakdown('catalog_orders.source')
  end

  def by_delivery
    breakdown("catalog_orders.freight->>'name'")
  end

  def by_seller
    rows = breakdown('catalog_orders.seller_id')
    names = account.users.where(id: rows.pluck(:key)).pluck(:id, :name).to_h.transform_keys(&:to_s)
    rows.each { |row| row[:name] = names[row[:key]] }
  end

  def by_inbox
    rows = breakdown('catalog_orders.inbox_id')
    names = account.inboxes.where(id: rows.pluck(:key)).pluck(:id, :name).to_h.transform_keys(&:to_s)
    rows.each { |row| row[:name] = names[row[:key]] }
  end

  # The money that came in, by how it was paid.
  def received_by_method
    Catalog::OrderPayment.where(order_id: sales.select(:id)).group(:payment_method).order(Arel.sql('SUM(amount) DESC'))
                         .pluck(:payment_method, Arel.sql('COUNT(*)'), Arel.sql('SUM(amount)'))
                         .map { |method, count, amount| { key: method, payments: count, amount: amount } }
  end

  # Average ticket by category: what the category sold over the orders that had it.
  def by_category
    rows = sold_items.group('catalog_products.category_id').order(Arel.sql('SUM(catalog_order_items.total) DESC'))
                     .pluck('catalog_products.category_id', Arel.sql('COUNT(DISTINCT catalog_order_items.order_id)'),
                            Arel.sql('SUM(catalog_order_items.quantity)'), Arel.sql('SUM(catalog_order_items.total)'))
    categories = account.catalog_categories.includes(parent: { parent: :parent }).where(id: rows.map(&:first)).index_by(&:id)
    rows.map do |id, count, units, revenue|
      { key: id&.to_s || NO_VALUE, name: categories[id]&.path, orders: count, units: units, revenue: revenue,
        average_ticket: average(revenue, count), share: share(revenue, items_total) }
    end
  end

  def top_products
    sold_items.group('catalog_order_items.sku', 'catalog_order_items.kind').order(Arel.sql('SUM(catalog_order_items.total) DESC')).limit(top_limit)
              .pluck('catalog_order_items.sku', 'catalog_order_items.kind', Arel.sql('MAX(catalog_order_items.name)'),
                     Arel.sql('COUNT(DISTINCT catalog_order_items.order_id)'), Arel.sql('SUM(catalog_order_items.quantity)'),
                     Arel.sql('SUM(catalog_order_items.total)'))
              .map do |sku, kind, name, count, units, revenue|
      { sku: sku, kind: kind, name: name, orders: count, units: units, revenue: revenue, share: share(revenue, items_total) }
    end
  end

  def by_status
    orders.group(:overall_status).order(Arel.sql('COUNT(*) DESC'))
          .pluck(:overall_status, Arel.sql('COUNT(*)'), Arel.sql('SUM(catalog_orders.total)'))
          .map { |status, count, revenue| { key: status, orders: count, revenue: revenue } }
  end

  def by_city
    city = "NULLIF(CONCAT_WS('/', catalog_orders.delivery_address->>'city', catalog_orders.delivery_address->>'state'), '')"
    rows = breakdown(city)
    @full ? rows : rows.first(TOP_LIMIT)
  end

  # Orders, revenue and average ticket of the sales grouped by a column; empty values come as 'none'.
  def breakdown(column)
    sales.group(Arel.sql(column)).order(Arel.sql('SUM(catalog_orders.total) DESC'))
         .pluck(Arel.sql(column), Arel.sql('COUNT(*)'), Arel.sql('SUM(catalog_orders.total)'))
         .map do |key, count, revenue|
      { key: key.nil? ? NO_VALUE : key.to_s, orders: count, revenue: revenue, average_ticket: average(revenue, count), share: share(revenue) }
    end
  end

  def sold_items
    items = Catalog::OrderItem.where(order_id: sales.select(:id))
                              .joins('LEFT JOIN catalog_variants ON catalog_variants.id = catalog_order_items.variant_id')
                              .joins('LEFT JOIN catalog_products ON catalog_products.id = catalog_variants.product_id')
    params[:category_id].present? ? items.where(catalog_products: { category_id: category_ids }) : items
  end

  def category_items
    Catalog::OrderItem.joins(variant: :product).where(catalog_products: { category_id: category_ids })
  end

  def category_ids
    @category_ids ||= account.catalog_categories.with_descendant_ids([params[:category_id].to_i]).to_a
  end

  def top_limit
    TOP_LIMIT unless @full
  end

  def revenue_total
    @revenue_total ||= sales.sum(:total)
  end

  # Categories and products are shares of what the items sold, without freight and discount.
  def items_total
    @items_total ||= sold_items.sum('catalog_order_items.total')
  end

  def share(revenue, total = revenue_total)
    total.zero? ? 0 : (revenue * 100 / total).round(1)
  end

  def average(total, count)
    count.to_i.zero? ? 0 : (total / count).round(2)
  end

  def period
    Time.zone.at(params.fetch(:since).to_i)..Time.zone.at(params.fetch(:until).to_i)
  end

  def quoted_timezone
    ActiveRecord::Base.connection.quote(ActiveSupport::TimeZone[params[:timezone].to_s]&.tzinfo&.name || 'UTC')
  end
end
