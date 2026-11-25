class Cosmos::Tools::FirecrawlParserJob < ApplicationJob
  queue_as :low

  # The plan filled up while Firecrawl was still delivering pages.
  discard_on Cosmos::Document::LimitExceededError

  def perform(assistant_id:, payload:)
    assistant = Cosmos::Assistant.find(assistant_id)
    metadata = payload[:metadata]

    canonical_url = normalize_link(metadata['sourceURL'].presence || metadata['url'])
    document = assistant.documents.find_or_initialize_by(
      external_link: canonical_url
    )
    content = payload[:markdown].to_s.truncate(Cosmos::Documents::SinglePageFetcher::CONTENT_MAX_LENGTH, omission: '')

    document.update!(
      external_link: canonical_url,
      content: content,
      content_fingerprint: Cosmos::Documents::SyncService.fingerprint(content),
      name: metadata['title']&.truncate(Cosmos::Documents::SinglePageFetcher::TITLE_MAX_LENGTH, omission: ''),
      status: :available,
      sync_status: :synced,
      last_synced_at: Time.current,
      last_sync_attempted_at: Time.current,
      last_sync_error_code: nil
    )
  rescue Cosmos::Document::LimitExceededError
    raise
  rescue StandardError => e
    raise "Failed to parse FireCrawl data: #{e.message}"
  end

  private

  def normalize_link(raw_url)
    raw_url.to_s.delete_suffix('/')
  end
end
