# A line of the cart. Name, SKU and price are copied when the item is added, so the
# cart keeps what was offered even if the catalog changes later. Services, essential
# items and add-ons hang from the product they were offered with.
# == Schema Information
#
# Table name: catalog_cart_items
#
#  id             :bigint           not null, primary key
#  added_by       :string           not null
#  automatic      :boolean          default(FALSE), not null
#  kind           :string           default("product"), not null
#  name           :string           not null
#  quantity       :decimal(14, 3)   default(1.0), not null
#  sku            :string           not null
#  unit_price     :decimal(14, 2)   not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  cart_id        :bigint           not null
#  parent_item_id :bigint
#  variant_id     :bigint
#
# Indexes
#
#  index_catalog_cart_items_on_cart_id         (cart_id)
#  index_catalog_cart_items_on_parent_item_id  (parent_item_id)
#  index_catalog_cart_items_on_variant_id      (variant_id)
#
class Catalog::CartItem < ApplicationRecord
  self.table_name = 'catalog_cart_items'

  KINDS = %w[product service essential addon].freeze

  belongs_to :cart, class_name: 'Catalog::Cart', inverse_of: :items, touch: true
  belongs_to :variant, class_name: 'Catalog::Variant', optional: true, inverse_of: :cart_items
  belongs_to :parent_item, class_name: 'Catalog::CartItem', optional: true, inverse_of: :child_items
  has_many :child_items, class_name: 'Catalog::CartItem', foreign_key: :parent_item_id, dependent: :destroy, inverse_of: :parent_item

  validates :kind, inclusion: { in: KINDS }
  validates :added_by, inclusion: { in: Catalog::Cart::ADDED_BY }
  validates :sku, :name, presence: true
  validates :quantity, numericality: { greater_than: 0 }
  validates :unit_price, numericality: { greater_than_or_equal_to: 0 }

  after_destroy :reset_checkout
  # A cart that changes goes back to shopping: the freight and the summary no longer hold.
  # In SQL, so a cart loaded elsewhere with an older step can't keep it.
  after_save :reset_checkout

  # Rounded per line, as the order item stores it, so lines, cart and order totals agree.
  def total
    (quantity * unit_price).round(2)
  end

  private

  def reset_checkout
    Catalog::Cart.where(id: cart_id).where.not(checkout_step: nil).update_all(checkout_step: nil, updated_at: Time.current)
  end
end
