# == Schema Information
#
# Table name: catalog_freight_zip_ranges
#
#  id               :bigint           not null, primary key
#  label            :string
#  lead_days        :integer
#  value            :decimal(14, 2)   not null
#  zip_end          :string           not null
#  zip_start        :string           not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  freight_table_id :bigint           not null
#
# Indexes
#
#  index_catalog_freight_zip_ranges_on_freight_table_id  (freight_table_id)
#
# Foreign Keys
#
#  fk_rails_...  (freight_table_id => catalog_freight_tables.id) ON DELETE => cascade
#
class Catalog::FreightZipRange < ApplicationRecord
  self.table_name = 'catalog_freight_zip_ranges'

  belongs_to :freight_table, class_name: 'Catalog::FreightTable', inverse_of: :zip_ranges

  validates :zip_start, :zip_end, format: { with: Catalog::ZIP_FORMAT }
  validates :value, numericality: { greater_than_or_equal_to: 0 }
  validates :lead_days, numericality: { greater_than_or_equal_to: 0, only_integer: true }, allow_nil: true
  # A CEP has 8 digits, so it sorts the same as text and as a number.
  validate { errors.add(:zip_end, :greater_than_or_equal_to, count: zip_start) if zip_start && zip_end && zip_start > zip_end }

  before_validation do
    self.zip_start = Catalog.normalize_zip(zip_start)
    self.zip_end = Catalog.normalize_zip(zip_end)
  end

  def includes?(zip_code)
    zip_code.between?(zip_start, zip_end)
  end
end
