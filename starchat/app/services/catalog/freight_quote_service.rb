# Quotes the delivery to a CEP with every active freight table of the account, as Starrp
# does: the tables that deliver come with value and lead time, cheapest first, and the
# others with the reason, so whoever quotes can tell the customer why.
#
# Distance: the CEP coordinate from AwesomeAPI, or BrasilAPI when it has none (kept in
# Catalog::ZipCoordinate), and road km from the public OSRM (kept in Catalog::ZipDistance).
# With OSRM down the quote uses the straight line × ROAD_FACTOR and says it is an estimate.
class Catalog::FreightQuoteService
  ZIP_SOURCES = {
    'awesomeapi' => 'https://cep.awesomeapi.com.br/json/%<zip>s',
    'brasilapi' => 'https://brasilapi.com.br/api/cep/v2/%<zip>s'
  }.freeze
  ROUTE_URL = 'https://router.project-osrm.org/route/v1/driving/%<lng1>s,%<lat1>s;%<lng2>s,%<lat2>s?overview=false'.freeze
  # Roads are never straight: 1.3 is the usual logistics detour factor.
  ROAD_FACTOR = 1.3
  EARTH_KM = 6371.0

  class Unavailable < StandardError; end

  Quote = Struct.new(:table, :value, :lead_days, :distance_km, :detail, :error, :retryable, keyword_init: true)

  pattr_initialize [:account!, :zip_code!]

  def perform
    zip = valid_zip
    quotes = account.catalog_freight_tables.where(active: true).includes(:zip_ranges).ordered.map do |table|
      quote(table, zip)
    rescue Catalog::GeoClient::Error => e
      reserve_quote(table) || Quote.new(table: table, error: e.message, retryable: true)
    rescue Unavailable => e
      Quote.new(table: table, error: e.message)
    end
    quotes.sort_by { |quote| [quote.value.nil? ? 1 : 0, quote.value || 0] }
  end

  private

  def valid_zip
    Catalog.normalize_zip(zip_code).tap do |zip|
      raise Unavailable, I18n.t('catalog.freight.invalid_zip', zip: zip_code) unless zip&.match?(Catalog::ZIP_FORMAT)
    end
  end

  def quote(table, zip)
    table.distance? ? by_distance(table, zip) : by_range(table, zip)
  end

  def by_range(table, zip)
    best = table.zip_ranges.select { |range| range.includes?(zip) }.min_by { |range| [range.zip_end.to_i - range.zip_start.to_i, range.zip_start] }
    raise Unavailable, I18n.t('catalog.freight.zip_not_covered', zip: zip, table: table.name) unless best

    Quote.new(table: table, value: best.value, lead_days: best.lead_days || table.lead_days,
              detail: best.label.presence || I18n.t('catalog.freight.range_label', start: best.zip_start, end: best.zip_end))
  end

  def by_distance(table, zip)
    km, exact = km_between(table.origin_zip, zip)
    max = table.max_distance_km
    raise Unavailable, I18n.t('catalog.freight.too_far', km: format_km(km), max: format_km(max)) if max && km > max

    value = [table.fixed_fee + (km * table.price_per_km).round(2), table.min_value].max
    Quote.new(table: table, value: value, lead_days: table.lead_days, distance_km: km,
              detail: I18n.t(exact ? 'catalog.freight.road_km' : 'catalog.freight.estimated_km', km: format_km(km)))
  end

  # The table's reserve value when the CEP can't be located at all, so the sale doesn't stop on it.
  def reserve_quote(table)
    return unless table.reserve_value

    Quote.new(table: table, value: table.reserve_value, lead_days: table.lead_days, detail: I18n.t('catalog.freight.reserve_value'))
  end

  # [road km with one decimal, whether it came from a route rather than an estimate]
  def km_between(origin, destination)
    saved = Catalog::ZipDistance.find_by(origin: origin, destination: destination)
    return [saved.km, true] if saved

    km, exact = road_km(coordinate(origin), coordinate(destination))
    Catalog::ZipDistance.create_or_find_by!(origin: origin, destination: destination) { |distance| distance.km = km } if exact
    [km, exact]
  end

  def road_km(from, to)
    route = Catalog::GeoClient.get_json(format(ROUTE_URL, lat1: from[0], lng1: from[1], lat2: to[0], lng2: to[1]))
    leg = route['routes'].first if route['routes'].is_a?(Array)
    distance = leg['distance'] if leg.is_a?(Hash)
    raise Catalog::GeoClient::Error unless distance.is_a?(Numeric) && distance.finite? && distance >= 0

    [(distance.to_d / 1000).round(1), true]
  rescue Catalog::GeoClient::Error
    [(straight_km(from, to) * ROAD_FACTOR).to_d.round(1), false]
  end

  def straight_km(from, to)
    lat1, lng1, lat2, lng2 = [*from, *to].map { |degrees| degrees.to_f * Math::PI / 180 }
    half = (Math.sin((lat2 - lat1) / 2)**2) + (Math.cos(lat1) * Math.cos(lat2) * (Math.sin((lng2 - lng1) / 2)**2))
    2 * EARTH_KM * Math.asin(Math.sqrt(half))
  end

  def coordinate(zip)
    saved = Catalog::ZipCoordinate.find_by(zip_code: zip)
    return [saved.latitude, saved.longitude] if saved

    ZIP_SOURCES.each do |source, url|
      point = point_from(source, Catalog::GeoClient.get_json(format(url, zip: zip)))
      next unless point

      Catalog::ZipCoordinate.create_or_find_by!(zip_code: zip) do |found|
        found.assign_attributes(latitude: point[0], longitude: point[1], source: source)
      end
      return point
    rescue Catalog::GeoClient::Error
      next
    end
    raise Catalog::GeoClient::Error, I18n.t('catalog.freight.zip_not_found', zip: zip)
  end

  def point_from(source, data)
    lat, lng = source == 'awesomeapi' ? data.values_at('lat', 'lng') : data.dig('location', 'coordinates')&.values_at('latitude', 'longitude')
    [lat.to_d, lng.to_d] if lat.present? && lng.present?
  end

  def format_km(km)
    ActiveSupport::NumberHelper.number_to_rounded(km, precision: 1, separator: ',')
  end
end
