class Cosmos::Tools::ChooseFreightTool < Cosmos::Tools::CatalogBaseTool
  description 'The customer chose a freight option from the list: sends the order summary with the "Go to payment" button.'
  parameter :option, type: 'string', description: 'The freight option the customer chose, as they sent it'

  def perform(tool_context, option:)
    run_flow(tool_context) { |flow| flow.choose_freight(option) }
  end
end
