# The unit that is sold and stocked: SKU, price and stock. Variation options
# ({ "Color" => "Blue", "Size" => "M" }) describe it within its product.
# == Schema Information
#
# Table name: catalog_variants
#
#  id                :bigint           not null, primary key
#  active            :boolean          default(TRUE), not null
#  is_default        :boolean          default(FALSE), not null
#  name              :string
#  options           :jsonb            not null
#  position          :integer          default(0), not null
#  price             :decimal(14, 2)   default(0.0), not null
#  promotional_price :decimal(14, 2)
#  sku               :string           not null
#  stock_quantity    :decimal(14, 3)   default(0.0), not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  account_id        :bigint           not null
#  product_id        :bigint           not null
#
# Indexes
#
#  index_catalog_variants_on_account_id_and_sku  (account_id,sku) UNIQUE
#  index_catalog_variants_on_product_id          (product_id)
#  index_catalog_variants_one_default            (product_id) UNIQUE WHERE is_default
#
class Catalog::Variant < ApplicationRecord
  self.table_name = 'catalog_variants'

  META_CATALOG_ATTRIBUTES = %w[sku name price promotional_price stock_quantity active].freeze

  belongs_to :account
  belongs_to :product, class_name: 'Catalog::Product', inverse_of: :variants
  has_many :kit_components, class_name: 'Catalog::KitComponent', dependent: :restrict_with_error, inverse_of: :variant
  has_many :cart_items, class_name: 'Catalog::CartItem', dependent: :nullify, inverse_of: :variant
  has_many :order_items, class_name: 'Catalog::OrderItem', dependent: :nullify, inverse_of: :variant
  has_one_attached :image

  validates :sku, presence: true, uniqueness: { scope: :account_id }
  validates :price, numericality: { greater_than_or_equal_to: 0 }
  validates :promotional_price, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :stock_quantity, numericality: true
  validate :options_are_flat_strings
  validate :image_is_supported

  before_validation :inherit_account_from_product
  after_update_commit :sync_meta_catalog
  after_destroy_commit { Catalog::MetaCatalogDeleteJob.perform_later(account, [sku]) }
  before_validation { self.sku = sku&.strip }

  def display_name
    name.present? ? "#{product.name} - #{name}" : product.name
  end

  def effective_price
    promotional_price || price
  end

  # The variant's own image, or the product's first one.
  def display_image
    image.attached? ? image : product.images.first
  end

  # Units that can still be sold, or nil when the stock isn't limited. A kit holds what its components allow.
  def available_quantity
    return stock_quantity if product.keeps_stock?

    product.stock_quantity if product.kit?
  end

  private

  def sync_meta_catalog
    return unless META_CATALOG_ATTRIBUTES.intersect?(saved_changes.keys)

    Catalog::MetaCatalogDeleteJob.perform_later(account, [sku_before_last_save]) if saved_change_to_sku?
    Catalog::MetaCatalogSyncJob.schedule(account)
  end

  def inherit_account_from_product
    self.account_id ||= product&.account_id
  end

  def image_is_supported
    errors.add(:image, :invalid) if image.attached? && Catalog::Product::IMAGE_CONTENT_TYPES.exclude?(image.content_type)
  end

  def options_are_flat_strings
    valid = options.is_a?(Hash) && options.all? { |key, value| key.is_a?(String) && value.is_a?(String) }
    errors.add(:options, :invalid) unless valid
  end
end
