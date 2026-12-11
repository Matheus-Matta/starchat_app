# The payment options offered to customers. Agents read them to sell; administrators change them.
class Api::V1::Accounts::Catalog::PaymentOptionsController < Api::V1::Accounts::Catalog::BaseController
  OPTION_PARAMS = {
    'pix' => %i[enabled label], 'credit_card' => %i[enabled label max_installments],
    'on_delivery' => [:enabled, :label, { methods: Catalog::PaymentOptions::DELIVERY_METHODS }]
  }.freeze

  rescue_from CustomExceptions::Catalog::PaymentError, with: :render_error_response

  def show
    render_options
  end

  def update
    payment_options.update(params.require(:options).permit(OPTION_PARAMS).to_h)
    render_options
  end

  private

  def payment_options
    @payment_options ||= Catalog::PaymentOptions.new(Current.account)
  end

  def render_options
    render json: { checkout_active: payment_options.checkout_active?, options: payment_options.all,
                   place_order_without_payment: Current.account.catalog_place_order_without_payment.present?,
                   arrange_label: payment_options.label_for(Catalog::PaymentOptions::ARRANGE_KEY),
                   webhook_url: "#{ENV.fetch('FRONTEND_URL', '')}/webhooks/mercado_pago/#{Current.account.id}" }
  end
end
