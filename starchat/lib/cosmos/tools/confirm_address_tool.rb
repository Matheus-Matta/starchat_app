class Cosmos::Tools::ConfirmAddressTool < Cosmos::Tools::CatalogBaseTool
  description 'The customer confirmed the delivery address, by tapping "Confirm address" or in their own words ("yes", "that\'s right"): sends the list of freight options to choose.'

  def perform(tool_context)
    run_flow(tool_context, &:confirm_address)
  end
end
