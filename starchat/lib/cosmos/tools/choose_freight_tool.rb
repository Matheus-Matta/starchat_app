class Cosmos::Tools::ChooseFreightTool < Cosmos::Tools::CatalogBaseTool
  description 'The customer chose a freight option from the list: sends the order summary with the "Go to payment" button.'
  parameter :option, type: 'string', description: 'The freight option the customer chose: the exact title of the choice that matches what they tapped or wrote, without the price and lead time in parentheses'

  def perform(tool_context, option:)
    run_flow(tool_context) { |flow| flow.choose_freight(option) }
  end
end
