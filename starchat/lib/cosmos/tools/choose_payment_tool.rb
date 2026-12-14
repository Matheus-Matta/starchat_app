class Cosmos::Tools::ChoosePaymentTool < Cosmos::Tools::CatalogBaseTool
  description 'The customer chose how to pay. Pix or credit card places the order and sends the Mercado Pago payment button; ' \
              'paying on delivery sends the list of ways to pay on delivery; arranging the payment places the order for a seller ' \
              'to arrange it.'
  parameter :option, type: 'string', description: 'The payment option the customer chose: the exact title of the choice that matches what they tapped or wrote'

  def perform(tool_context, option:)
    run_flow(tool_context) { |flow| flow.choose_payment(option) }
  end
end
