class Cosmos::Tools::SearchProductsTool < Cosmos::Tools::CatalogBaseTool
  description 'Search the product and service catalog by what the customer needs or by name, reference or SKU. ' \
              'Returns products with their variants, prices and stock.'
  param :query, type: 'string', desc: 'What the customer is looking for, in their own words, or a product name or SKU'

  def perform(_tool_context, query:)
    products = Catalog::ProductSearchService.new(account: @assistant.account, query: query).perform
    log_tool_usage('searched_products', query: query, count: products.size)
    return "No products found for: #{query}" if products.empty?

    products.map { |product| product_payload(product) }.to_json
  end

  private

  def safe_to_run_after_new_customer_message?
    true
  end
end
