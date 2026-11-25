json.payload do
  json.array! @documents do |document|
    # Content can reach 200k characters; the details panel fetches it on open.
    json.partial! 'api/v1/models/cosmos/document', formats: [:json], resource: document, include_content: false
    json.used_in_conversations_count @document_usage_counts.fetch(document.id, 0) if @document_usage_counts
  end
end

json.meta do
  json.total_count @documents_count
  json.page @current_page
  json.sync_interval_hours @sync_interval_hours if @sync_interval_hours.present?
end
