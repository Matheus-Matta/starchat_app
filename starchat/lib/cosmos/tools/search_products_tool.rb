class Cosmos::Tools::SearchProductsTool < Cosmos::Tools::CatalogBaseTool
  read_only!

  MAX_RESULTS = 8

  description 'Search the product and service catalog by what the customer needs, or by a name, reference or SKU code. ' \
              'Returns products with their variants, prices and stock; a product whose reference, or a variant whose SKU, ' \
              'is exactly the code searched comes first with `matches_code: true`.'
  parameter :query, type: 'string', description: 'What the customer is looking for in their own words, or the product code they sent'

  def perform(_tool_context, query:)
    return 'Describe what the customer is looking for' if query.blank?

    search = Catalog::ProductSearchService.new(account: @assistant.account, query: query)
    products = search.perform.includes(:category, :brand, :variants).limit(MAX_RESULTS).to_a
    log_tool_usage('searched_products', query: query, count: products.size)
    return "No products found for: #{query}" if products.empty?

    code_variant_ids = search.exact_code_variants.pluck(:id)
    code_product_ids = search.exact_code_product_ids.pluck(:id)
    products.map do |product|
      payload = product_payload(product, code_variant_ids: code_variant_ids)
      code_product_ids.include?(product.id) ? { matches_code: true, **payload } : payload
    end.to_json
  end
end
