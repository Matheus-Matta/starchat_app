# Services the customer picks one of for each item, as "Assembly": Simple or Complete.
# Choosing a service of the group for an item replaces the one it had.
# == Schema Information
#
# Table name: catalog_service_groups
#
#  id         :bigint           not null, primary key
#  name       :string           not null
#  position   :integer          default(0), not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  account_id :bigint           not null
#
# Indexes
#
#  index_catalog_service_groups_uniqueness  (account_id, lower((name)::text)) UNIQUE
#
class Catalog::ServiceGroup < ApplicationRecord
  self.table_name = 'catalog_service_groups'

  belongs_to :account
  has_many :services, class_name: 'Catalog::Product', dependent: :nullify, inverse_of: :service_group

  validates :name, presence: true, uniqueness: { scope: :account_id, case_sensitive: false }

  scope :ordered, -> { order(:position, :name) }
end
