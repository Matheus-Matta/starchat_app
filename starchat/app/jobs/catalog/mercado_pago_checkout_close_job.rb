# Cancels a Mercado Pago payment link that no longer matches what its order owes (the order
# was cancelled, discounted or paid another way), so the customer can't pay it on top.
# A link already paid is left alone: Catalog::MercadoPagoPaymentJob handles its payment.
class Catalog::MercadoPagoCheckoutCloseJob < ApplicationJob
  queue_as :default

  retry_on Catalog::MercadoPagoClient::Error, wait: :polynomially_longer, attempts: 5

  def perform(account_id, mp_order_id)
    account = Account.find(account_id)
    client = Catalog::MercadoPagoClient.for(account)
    return if client.nil? || Catalog::MercadoPagoClient::PAID_STATUSES.include?(client.close_order(mp_order_id))

    # A closed link can't be paid: it must not come back as the order's link once the balance matches it again.
    order = account.catalog_orders.find_by("checkout->>'mp_order_id' = ?", mp_order_id)
    order&.with_lock { order.update!(checkout: nil) if order.checkout&.dig('mp_order_id') == mp_order_id }
  end
end
