# Mercado Pago tells about Checkout Pro orders here, signed with the webhook secret of the
# account's integration. The notification is only an order id: the job reads the order from
# the API with the account's token.
class Webhooks::MercadoPagoController < ActionController::API
  def process_payload
    hook = Catalog::MercadoPagoClient.hook_for(Account.find(params[:account_id]))
    return head :not_found unless hook
    return head :unauthorized unless valid_signature?(hook.settings['webhook_secret'])

    Catalog::MercadoPagoPaymentJob.perform_later(hook.account_id, order_id) if params[:type] == 'order'
    head :ok
  end

  private

  def order_id
    request.query_parameters['data.id'] || params.dig(:data, :id).to_s
  end

  # x-signature is "ts=...,v1=...": v1 is the HMAC-SHA256 of the manifest below with the secret.
  def valid_signature?(secret)
    return false if secret.blank?

    signature = request.headers['x-signature'].to_s.split(',').to_h { |part| part.strip.split('=', 2).values_at(0, 1) }
    manifest = "id:#{order_id.downcase};request-id:#{request.headers['x-request-id']};ts:#{signature['ts']};"
    ActiveSupport::SecurityUtils.secure_compare(OpenSSL::HMAC.hexdigest('SHA256', secret, manifest), signature['v1'].to_s)
  end
end
