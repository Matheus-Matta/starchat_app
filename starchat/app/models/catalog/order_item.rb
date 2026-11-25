# A line of the order, copied from the cart: renaming the product or changing its price
# doesn't rewrite a sale. Services, essential items and add-ons hang from their product.
# == Schema Information
#
# Table name: catalog_order_items
#
#  id             :bigint           not null, primary key
#  kind           :string           default("product"), not null
#  name           :string           not null
#  position       :integer          default(0), not null
#  quantity       :decimal(14, 3)   default(1.0), not null
#  sku            :string           not null
#  total          :decimal(14, 2)   not null
#  unit           :string
#  unit_price     :decimal(14, 2)   not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  order_id       :bigint           not null
#  parent_item_id :bigint
#  variant_id     :bigint
#
# Indexes
#
#  index_catalog_order_items_on_order_id        (order_id)
#  index_catalog_order_items_on_parent_item_id  (parent_item_id)
#  index_catalog_order_items_on_variant_id      (variant_id)
#
class Catalog::OrderItem < ApplicationRecord
  self.table_name = 'catalog_order_items'

  belongs_to :order, class_name: 'Catalog::Order', inverse_of: :items
  belongs_to :variant, class_name: 'Catalog::Variant', optional: true, inverse_of: :order_items
  belongs_to :parent_item, class_name: 'Catalog::OrderItem', optional: true

  validates :kind, inclusion: { in: Catalog::CartItem::KINDS }
  validates :sku, :name, presence: true
  validates :quantity, numericality: { greater_than: 0 }
  validates :unit_price, numericality: { greater_than_or_equal_to: 0 }

  before_validation { self.total = quantity.to_d * unit_price.to_d }
end
