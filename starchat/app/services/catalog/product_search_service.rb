# Finds sellable products for Cosmos: exact matches on name, reference or SKU first,
# then the products closest in meaning to what the customer described.
class Catalog::ProductSearchService
  DEFAULT_LIMIT = 8

  pattr_initialize [:account!, :query!, { limit: DEFAULT_LIMIT }]

  def self.search_text(product)
    [
      product.name, product.category&.path, product.brand&.name,
      product.variants.filter_map { |variant| variant.options.values.join(' ').presence }.uniq.join(', ').presence,
      ActionController::Base.helpers.strip_tags(product.description)
    ].compact_blank.join('. ')
  end

  def perform
    keyword_matches = sellable.search(query).limit(limit).to_a
    return keyword_matches if keyword_matches.size >= limit

    keyword_matches + semantic_matches(limit - keyword_matches.size, keyword_matches.map(&:id))
  end

  private

  def sellable
    account.catalog_products.where(active: true).includes(:category, :brand, :variants)
  end

  def semantic_matches(count, excluded_ids)
    embedding = Cosmos::Llm::EmbeddingService.new(account: account).get_embedding(query)
    sellable.where.not(id: excluded_ids).where.not(embedding: nil).nearest_neighbors(:embedding, embedding, distance: 'cosine').limit(count).to_a
  end
end
