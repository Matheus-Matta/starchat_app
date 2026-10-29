# A kit is a product made of variants: the kit carries "T-shirt M / Blue", not "the T-shirt".
# == Schema Information
#
# Table name: catalog_kit_components
#
#  id         :bigint           not null, primary key
#  quantity   :decimal(14, 3)   default(1.0), not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  account_id :bigint           not null
#  kit_id     :bigint           not null
#  variant_id :bigint           not null
#
# Indexes
#
#  index_catalog_kit_components_on_kit_id_and_variant_id  (kit_id,variant_id) UNIQUE
#  index_catalog_kit_components_on_variant_id             (variant_id)
#
class Catalog::KitComponent < ApplicationRecord
  self.table_name = 'catalog_kit_components'

  belongs_to :account
  belongs_to :kit, class_name: 'Catalog::Product', inverse_of: :kit_components
  belongs_to :variant, class_name: 'Catalog::Variant', inverse_of: :kit_components

  validates :quantity, numericality: { greater_than: 0 }
  validates :variant_id, uniqueness: { scope: :kit_id }
  validate :kit_and_component_are_compatible

  before_validation { self.account_id ||= kit&.account_id }

  private

  def kit_and_component_are_compatible
    errors.add(:kit, :invalid) unless kit&.kit?
    errors.add(:variant, :invalid) if variant && (variant.account_id != account_id || variant.product.kit? || variant.product.service?)
  end
end
