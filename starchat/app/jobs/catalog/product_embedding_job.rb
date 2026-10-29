# Indexes what a product is, so Cosmos can find it from what the customer needs.
class Catalog::ProductEmbeddingJob < ApplicationJob
  queue_as :low

  def perform(product)
    embedding = Cosmos::Llm::EmbeddingService.new(account: product.account).get_embedding(Catalog::ProductSearchService.search_text(product))
    product.update_column(:embedding, embedding)
  end
end
