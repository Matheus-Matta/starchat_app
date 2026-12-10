# One way of charging the delivery, as in Starrp:
# - by distance: road km from the origin CEP, a fixed fee plus km × price, never below the
#   minimum and no delivery past the maximum distance;
# - by CEP range: the value (and lead time) of the range holding the CEP, the narrowest
#   when several do.
# Quotes come from Catalog::FreightQuoteService.
# == Schema Information
#
# Table name: catalog_freight_tables
#
#  id              :bigint           not null, primary key
#  active          :boolean          default(TRUE), not null
#  fixed_fee       :decimal(14, 2)   default(0.0), not null
#  kind            :string           default("zip_range"), not null
#  lead_days       :integer          default(0), not null
#  max_distance_km :decimal(8, 1)
#  min_value       :decimal(14, 2)   default(0.0), not null
#  name            :string           not null
#  origin_zip      :string
#  position        :integer          default(0), not null
#  price_per_km    :decimal(14, 2)
#  reserve_value   :decimal(14, 2)
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#
# Indexes
#
#  index_catalog_freight_tables_uniqueness  (account_id, lower((name)::text)) UNIQUE
#
class Catalog::FreightTable < ApplicationRecord
  self.table_name = 'catalog_freight_tables'

  KINDS = %w[zip_range distance].freeze

  belongs_to :account
  has_many :zip_ranges, -> { order(:zip_start) }, class_name: 'Catalog::FreightZipRange', dependent: :delete_all, inverse_of: :freight_table

  accepts_nested_attributes_for :zip_ranges, allow_destroy: true

  validates :name, presence: true, uniqueness: { scope: :account_id, case_sensitive: false }
  validates :kind, inclusion: { in: KINDS }
  validates :lead_days, numericality: { greater_than_or_equal_to: 0, only_integer: true }
  validates :fixed_fee, :min_value, numericality: { greater_than_or_equal_to: 0 }
  validates :origin_zip, format: { with: Catalog::ZIP_FORMAT }, allow_blank: true
  validates :origin_zip, :price_per_km, presence: true, if: :distance?
  validates :price_per_km, :max_distance_km, :reserve_value, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true

  before_validation { self.origin_zip = Catalog.normalize_zip(origin_zip) }

  scope :ordered, -> { order(:position, :name) }

  def distance?
    kind == 'distance'
  end
end
