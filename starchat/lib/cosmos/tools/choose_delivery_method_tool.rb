class Cosmos::Tools::ChooseDeliveryMethodTool < Cosmos::Tools::CatalogBaseTool
  description 'The customer chose how they pay on delivery: places the order and tells them it is confirmed.'
  parameter :option, type: 'string', description: 'The way to pay on delivery the customer chose, as they sent it'

  def perform(tool_context, option:)
    run_flow(tool_context) { |flow| flow.choose_delivery_method(option) }
  end
end
