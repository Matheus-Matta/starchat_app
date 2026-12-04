class Starchat::AuditLogIpLookupJob < ApplicationJob
  queue_as :low
  discard_on ActiveJob::DeserializationError

  def perform(audit)
    audit.resolve_ip_location!
  rescue StandardError => e
    Rails.logger.warn "Starchat::AuditLogIpLookupJob failed: #{e.message}"
  end
end
