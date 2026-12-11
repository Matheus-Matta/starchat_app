class Cosmos::Tools::GoToPaymentTool < Cosmos::Tools::CatalogBaseTool
  description 'The customer tapped "Go to payment" on the summary: sends the payment options, or passes the sale to a seller ' \
              'when the store offers no payment in the conversation.'

  def perform(tool_context)
    run_flow(tool_context, &:go_to_payment)
  end
end
