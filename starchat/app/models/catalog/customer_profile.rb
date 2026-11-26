# What selling to a contact needs besides their contact data, as in Starrp: whether they
# buy as a person or a company, their CPF or CNPJ and whether billing goes to the
# delivery address.
# == Schema Information
#
# Table name: catalog_customer_profiles
#
#  id                       :bigint           not null, primary key
#  billing_same_as_delivery :boolean          default(TRUE), not null
#  document                 :string
#  document_source          :string
#  person_type              :string           default("individual"), not null
#  created_at               :datetime         not null
#  updated_at               :datetime         not null
#  account_id               :bigint           not null
#  contact_id               :bigint           not null
#
# Indexes
#
#  index_catalog_customer_profiles_on_account_id_and_document  (account_id,document)
#  index_catalog_customer_profiles_on_contact_id               (contact_id) UNIQUE
#
class Catalog::CustomerProfile < ApplicationRecord
  self.table_name = 'catalog_customer_profiles'

  PERSON_TYPES = %w[individual company].freeze
  # Who filled the document: kept so a backfill never overwrites what a person typed.
  DOCUMENT_SOURCES = %w[agent cosmos api backfill].freeze

  belongs_to :account
  belongs_to :contact

  validates :person_type, inclusion: { in: PERSON_TYPES }
  validates :document_source, inclusion: { in: DOCUMENT_SOURCES }, allow_nil: true
  validate :document_is_valid, if: :document?

  before_validation do
    self.document = Catalog::Document.normalize(document)
    self.person_type = Catalog::Document.person_type(document) if document_changed? && document
  end
  after_save_commit :copy_document_to_open_carts, if: :saved_change_to_document?, unless: -> { document_source == 'backfill' }

  private

  def document_is_valid
    errors.add(:document, :invalid) unless Catalog::Document.valid?(document)
  end

  def copy_document_to_open_carts
    Catalog::Cart.where(contact_id: contact_id, status: 'open').update_all(customer_document: document, updated_at: Time.current)
  end
end
