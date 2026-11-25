# Fills the CPF or CNPJ of contacts and orders that came without one, in batches the
# workers take one by one, so a large account doesn't hold a single job for hours.
class Catalog::DocumentBackfillJob < ApplicationJob
  queue_as :low

  BATCH_SIZE = 500

  def perform(account)
    fill_orders_from_known_documents(account)
    contacts_without_document(account).in_batches(of: BATCH_SIZE) do |batch|
      Catalog::DocumentBackfillBatchJob.perform_later(account, batch.ids)
    end
  end

  private

  # Carts and orders taken before the contact's document was known get it now.
  def fill_orders_from_known_documents(account)
    %w[catalog_carts catalog_orders].each do |table|
      ActiveRecord::Base.connection.exec_update(ActiveRecord::Base.sanitize_sql_array([<<~SQL.squish, account.id]))
        UPDATE #{table} SET customer_document = profiles.document, updated_at = NOW()
        FROM catalog_customer_profiles profiles
        WHERE profiles.contact_id = #{table}.contact_id AND profiles.document IS NOT NULL
          AND #{table}.customer_document IS NULL AND #{table}.account_id = ?
      SQL
    end
  end

  def contacts_without_document(account)
    account.contacts.where.not(id: account.catalog_customer_profiles.where.not(document: nil).select(:contact_id))
  end
end
