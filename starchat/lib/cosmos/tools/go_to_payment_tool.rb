class Cosmos::Tools::GoToPaymentTool < Cosmos::Tools::CatalogBaseTool
  description 'The customer confirmed the order summary, by tapping "Go to payment" or in their own words: sends the payment options, or passes the sale to a seller ' \
              'when the store offers no payment in the conversation.'

  def perform(tool_context)
    run_flow(tool_context, &:go_to_payment)
  end
end
