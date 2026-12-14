class Cosmos::Tools::ChooseDeliveryMethodTool < Cosmos::Tools::CatalogBaseTool
  description 'The customer chose how they pay on delivery: places the order and tells them it is confirmed.'
  parameter :option, type: 'string', description: 'The way to pay on delivery the customer chose: the exact title of the choice that matches what they tapped or wrote'

  def perform(tool_context, option:)
    run_flow(tool_context) { |flow| flow.choose_delivery_method(option) }
  end
end
