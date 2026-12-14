class Cosmos::Tools::StartCheckoutTool < Cosmos::Tools::CatalogBaseTool
  description 'Start closing the sale once the customer wants to finish the order, by tapping the finish button or in their own words. ' \
              'Asks for what is missing, then sends their address with a Confirm button.'

  def perform(tool_context)
    run_flow(tool_context, &:start)
  end
end
