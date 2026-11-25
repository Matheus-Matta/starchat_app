class Catalog::DocumentBackfillBatchJob < ApplicationJob
  queue_as :low

  def perform(account, contact_ids)
    account.contacts.where(id: contact_ids).includes(:catalog_customer_profile).find_each do |contact|
      profile = contact.catalog_customer_profile || contact.build_catalog_customer_profile(account: account)
      next if profile.document.present?

      document = Catalog::DocumentFinderService.new(contact: contact).perform
      next unless document

      profile.update!(document: document, document_source: 'backfill')
      [Catalog::Cart, Catalog::Order].each do |model|
        model.where(contact: contact, customer_document: nil).update_all(customer_document: document, updated_at: Time.current)
      end
    end
  end
end
