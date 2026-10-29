# Syncs the account catalog to every WhatsApp Cloud inbox with a Meta catalog. Catalog
# edits schedule it with a short delay so a burst of changes, like an import, syncs once.
class Catalog::MetaCatalogSyncJob < ApplicationJob
  queue_as :low

  DEBOUNCE = 1.minute
  PENDING_KEY = 'CATALOG_META_SYNC_PENDING::%<account_id>d'.freeze

  def self.schedule(account)
    return if catalog_inboxes(account).empty?
    return unless Redis::Alfred.set(format(PENDING_KEY, account_id: account.id), 1, nx: true, ex: DEBOUNCE.to_i * 2)

    set(wait: DEBOUNCE).perform_later(account)
  end

  def self.catalog_inboxes(account)
    account.inboxes.where(channel_type: 'Channel::Whatsapp').includes(:channel).select { |inbox| Catalog.whatsapp_catalog_id(inbox) }
  end

  def perform(account, inbox = nil)
    Redis::Alfred.delete(format(PENDING_KEY, account_id: account.id)) if inbox.nil?

    (inbox ? [inbox] : self.class.catalog_inboxes(account)).each do |catalog_inbox|
      Catalog::MetaCatalogSyncService.new(inbox: catalog_inbox).perform
    rescue Catalog::MetaCatalogSyncService::Error => e
      Rails.logger.warn "[Catalog] Meta catalog sync failed for inbox #{catalog_inbox.id}: #{e.message}"
    end
  end
end
