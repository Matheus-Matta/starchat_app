# The Mercado Pago API with the access token of the account's integration. Payments go
# through Checkout Pro on the Orders API: an order gives the link where the customer pays.
class Catalog::MercadoPagoClient
  BASE_URL = 'https://api.mercadopago.com'.freeze
  APP_ID = 'mercado_pago'.freeze
  CANCELABLE_STATUSES = %w[created action_required].freeze
  # An order the customer already paid, or is paying.
  PAID_STATUSES = %w[processing processed].freeze

  class Error < StandardError
    attr_reader :status

    def initialize(message, status:)
      super(message)
      @status = status
    end

    # The access token is wrong, revoked or from another environment.
    def unauthorized?
      [401, 403].include?(status)
    end
  end

  pattr_initialize :access_token

  # nil when the account hasn't connected Mercado Pago.
  def self.for(account)
    hook = hook_for(account)
    hook && new(hook.settings['access_token'])
  end

  def self.hook_for(account)
    account.hooks.find_by(app_id: APP_ID, status: 'enabled')
  end

  def create_order(body, idempotency_key:)
    request(:post, '/v1/orders', body: body.to_json, headers: { 'X-Idempotency-Key' => idempotency_key })
  end

  def order(id)
    request(:get, "/v1/orders/#{ERB::Util.url_encode(id)}")
  end

  # Only an order nobody paid yet can be cancelled; returns the order status after the call,
  # so the caller sees when it was already paid (processing, processed) instead.
  def close_order(id)
    status = order(id)['status']
    return status unless CANCELABLE_STATUSES.include?(status)

    request(:post, "/v1/orders/#{ERB::Util.url_encode(id)}/cancel", headers: { 'X-Idempotency-Key' => SecureRandom.uuid })['status']
  end

  private

  def request(method, path, body: nil, headers: {})
    response = HTTParty.public_send(method, "#{BASE_URL}#{path}", body: body, timeout: 15,
                                                                  headers: { 'Authorization' => "Bearer #{access_token}",
                                                                             'Content-Type' => 'application/json' }.merge(headers))
    raise Error.new(error_message(response), status: response.code) unless response.success?

    response.parsed_response
  rescue Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout, SocketError, EOFError, OpenSSL::SSL::SSLError, Errno::ECONNREFUSED,
         Errno::ECONNRESET, Errno::ETIMEDOUT, Errno::EHOSTUNREACH, HTTParty::Error => e
    # Unreachable is a failed request too, so callers handle it as any other Mercado Pago error.
    raise Error.new(e.message, status: nil)
  end

  # The Orders API lists errors; the older APIs give one message.
  def error_message(response)
    body = response.parsed_response
    message = body.dig('errors', 0, 'message') || body['message'] if body.is_a?(Hash)
    message || "Mercado Pago responded #{response.code}"
  end
end
