class Cosmos::Llm::UpdateEmbeddingJob < ApplicationJob
  queue_as :low

  # Embeds the record's current text, so a job queued before a later edit can't store a stale vector.
  # The second argument only keeps jobs enqueued before this change runnable.
  def perform(record, _enqueued_content = nil)
    embedding = Cosmos::Llm::EmbeddingService.new(account: record.account).get_embedding(record.embedding_text)
    record.update!(embedding: embedding)
  end
end
