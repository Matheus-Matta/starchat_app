# A contact's address in the NF-e format, as in Starrp. One is the default delivery
# address and one may be the billing address; quoting the freight follows the default.
# == Schema Information
#
# Table name: catalog_customer_addresses
#
#  id         :bigint           not null, primary key
#  city       :string           not null
#  city_ibge  :string
#  complement :string
#  district   :string
#  is_billing :boolean          default(FALSE), not null
#  is_default :boolean          default(FALSE), not null
#  label      :string           default(""), not null
#  number     :string
#  reference  :string
#  state      :string           not null
#  street     :string           not null
#  zip_code   :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  account_id :bigint           not null
#  contact_id :bigint           not null
#
# Indexes
#
#  index_catalog_customer_addresses_on_contact_id  (contact_id)
#
class Catalog::CustomerAddress < ApplicationRecord
  self.table_name = 'catalog_customer_addresses'

  FIELDS = %w[label zip_code street number complement district city city_ibge state reference].freeze

  belongs_to :account
  belongs_to :contact

  validates :zip_code, format: { with: Catalog::ZIP_FORMAT }
  validates :street, :city, presence: true
  validates :state, format: { with: /\A[A-Z]{2}\z/ }

  before_validation do
    self.zip_code = Catalog.normalize_zip(zip_code)
    self.state = state.to_s.strip.upcase.presence
    self.is_default = true unless contact.catalog_addresses.where.not(id: id).exists?(is_default: true)
  end
  after_save :keep_single_default_and_billing
  after_commit :quote_freight_for_open_carts, on: [:create, :update], if: :delivery_changed?
  after_destroy_commit :promote_another_default_or_requote, if: :is_default

  scope :ordered, -> { order(is_default: :desc, created_at: :asc) }

  def to_snapshot
    slice(*FIELDS).merge('id' => id)
  end

  private

  def delivery_changed?
    is_default && saved_changes.keys.intersect?([*FIELDS, 'is_default'])
  end

  def keep_single_default_and_billing
    siblings = contact.catalog_addresses.where.not(id: id)
    siblings.where(is_default: true).update_all(is_default: false) if is_default
    siblings.where(is_billing: true).update_all(is_billing: false) if is_billing
  end

  def quote_freight_for_open_carts
    Catalog::CartFreightJob.perform_later(contact)
  end

  # The next address becomes the delivery address, which quotes again; without one, the
  # open carts lose their delivery.
  def promote_another_default_or_requote
    next_address = contact.catalog_addresses.ordered.first
    next_address ? next_address.update!(is_default: true) : quote_freight_for_open_carts
  end
end
