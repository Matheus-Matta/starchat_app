# Where a CEP is, looked up once: the free APIs have limits. Public data, shared by every account.
# == Schema Information
#
# Table name: catalog_zip_coordinates
#
#  id         :bigint           not null, primary key
#  latitude   :decimal(10, 7)   not null
#  longitude  :decimal(10, 7)   not null
#  source     :string           not null
#  zip_code   :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#
# Indexes
#
#  index_catalog_zip_coordinates_on_zip_code  (zip_code) UNIQUE
#
class Catalog::ZipCoordinate < ApplicationRecord
  self.table_name = 'catalog_zip_coordinates'

  validates :zip_code, presence: true, uniqueness: true
end
