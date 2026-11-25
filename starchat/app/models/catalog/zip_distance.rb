# Road km between two CEPs. Straight-line estimates aren't kept, so the next quote tries the route again.
# == Schema Information
#
# Table name: catalog_zip_distances
#
#  id          :bigint           not null, primary key
#  destination :string           not null
#  km          :decimal(8, 1)    not null
#  origin      :string           not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#
# Indexes
#
#  index_catalog_zip_distances_on_origin_and_destination  (origin,destination) UNIQUE
#
class Catalog::ZipDistance < ApplicationRecord
  self.table_name = 'catalog_zip_distances'

  validates :origin, uniqueness: { scope: :destination }
end
