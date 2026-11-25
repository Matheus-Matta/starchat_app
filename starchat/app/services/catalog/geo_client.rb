# The public CEP and route APIs the freight and the address lookup use. They answer at
# once or not at all: a slow API never holds a quote.
module Catalog::GeoClient
  TIMEOUT = 6

  class Error < StandardError; end

  module_function

  def get_json(url)
    response = HTTParty.get(url, timeout: TIMEOUT, headers: { 'User-Agent' => 'Starchats' })
    raise Error, response.code.to_s unless response.success? && response.parsed_response.is_a?(Hash)

    response.parsed_response
  rescue HTTParty::Error, SocketError, Timeout::Error, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError => e
    raise Error, e.message
  end
end
