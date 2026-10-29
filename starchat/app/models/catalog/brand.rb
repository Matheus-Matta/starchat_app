# == Schema Information
#
# Table name: catalog_brands
#
#  id         :bigint           not null, primary key
#  active     :boolean          default(TRUE), not null
#  name       :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  account_id :bigint           not null
#
# Indexes
#
#  index_catalog_brands_uniqueness  (account_id, lower((name)::text)) UNIQUE
#
class Catalog::Brand < ApplicationRecord
  self.table_name = 'catalog_brands'

  belongs_to :account
  has_many :products, class_name: 'Catalog::Product', dependent: :nullify, inverse_of: :brand

  validates :name, presence: true, uniqueness: { scope: :account_id, case_sensitive: false }

  scope :ordered, -> { order(:name) }
end
