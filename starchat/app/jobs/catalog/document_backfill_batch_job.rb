class Catalog::DocumentBackfillBatchJob < ApplicationJob
  queue_as :low

  def perform(account, contact_ids)
    account.contacts.where(id: contact_ids).includes(:catalog_customer_profile).find_each do |contact|
      next if contact.catalog_customer_profile&.document.present?

      document = Catalog::DocumentFinderService.new(contact: contact).perform
      next unless document

      fill_document(account, contact, document)
    end
  end

  private

  def fill_document(account, contact, document)
    Catalog::CustomerProfile.transaction do
      profile = account.catalog_customer_profiles.find_or_create_by!(contact_id: contact.id)
      profile.lock!
      next if profile.document.present?

      profile.update!(document: document, document_source: 'backfill')
      [Catalog::Cart, Catalog::Order].each do |model|
        model.where(account: account, contact: contact, customer_document: nil).update_all(customer_document: profile.document, updated_at: Time.current)
      end
    end
  end
end
