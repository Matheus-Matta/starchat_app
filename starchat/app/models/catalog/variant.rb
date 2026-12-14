# The unit that is sold and stocked: SKU, price and stock. Variation options
# ({ "Color" => "Blue", "Size" => "M" }) describe it within its product.
# == Schema Information
#
# Table name: catalog_variants
#
#  id                  :bigint           not null, primary key
#  active              :boolean          default(TRUE), not null
#  backorder           :boolean          default(FALSE), not null
#  barcode             :string
#  compare_at_price    :decimal(14, 2)
#  cost                :decimal(14, 2)
#  height              :decimal(10, 2)
#  is_default          :boolean          default(FALSE), not null
#  length              :decimal(10, 2)
#  min_stock           :decimal(14, 3)
#  name                :string
#  options             :jsonb            not null
#  position            :integer          default(0), not null
#  price               :decimal(14, 2)   default(0.0), not null
#  promotion_ends_at   :datetime
#  promotion_starts_at :datetime
#  promotional_price   :decimal(14, 2)
#  sku                 :string           not null
#  stock_quantity      :decimal(14, 3)   default(0.0), not null
#  weight              :decimal(14, 3)
#  width               :decimal(10, 2)
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  account_id          :bigint           not null
#  product_id          :bigint           not null
#
# Indexes
#
#  index_catalog_variants_on_account_id_and_barcode  (account_id,barcode) UNIQUE WHERE (barcode IS NOT NULL)
#  index_catalog_variants_on_account_id_and_sku      (account_id,sku) UNIQUE
#  index_catalog_variants_on_product_id              (product_id)
#  index_catalog_variants_one_default                (product_id) UNIQUE WHERE is_default
#
class Catalog::Variant < ApplicationRecord
  self.table_name = 'catalog_variants'

  META_CATALOG_ATTRIBUTES = %w[sku name price promotional_price promotion_starts_at promotion_ends_at stock_quantity backorder active].freeze
  # Pricing, logistics and stock details beyond the basics, the same in the form, the API and the spreadsheet.
  COMMERCE_ATTRIBUTES = %w[compare_at_price cost promotion_starts_at promotion_ends_at barcode weight length width height backorder
                           min_stock].freeze
  # GTIN-8, UPC-A (12), EAN-13 and GTIN-14.
  BARCODE_LENGTHS = [8, 12, 13, 14].freeze

  belongs_to :account
  belongs_to :product, class_name: 'Catalog::Product', inverse_of: :variants, touch: true
  has_many :kit_components, class_name: 'Catalog::KitComponent', dependent: :restrict_with_error, inverse_of: :variant
  has_many :cart_items, class_name: 'Catalog::CartItem', dependent: :nullify, inverse_of: :variant
  has_many :order_items, class_name: 'Catalog::OrderItem', dependent: :nullify, inverse_of: :variant
  has_one_attached :image

  validates :sku, presence: true, uniqueness: { scope: :account_id }
  validates :price, numericality: { greater_than_or_equal_to: 0 }
  validates :promotional_price, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: :price }, allow_nil: true
  validates :compare_at_price, :cost, :weight, :length, :width, :height, :min_stock, numericality: { greater_than_or_equal_to: 0 },
                                                                                     allow_nil: true
  validates :stock_quantity, numericality: true
  validates :barcode, uniqueness: { scope: :account_id }, allow_nil: true
  validate :barcode_is_gtin
  validate :promotion_period_in_order
  validate :options_are_flat_strings
  validate :image_is_supported

  # The variants whose promotional price holds now, as `on_sale?` checks one.
  scope :on_sale, lambda {
    now = Time.current
    where.not(promotional_price: nil).where(promotion_starts_at: [nil, ..now]).where(promotion_ends_at: [nil, now..])
  }

  before_validation :inherit_account_from_product
  after_update_commit :sync_meta_catalog
  after_destroy_commit { Catalog::MetaCatalogDeleteJob.perform_later(account, [sku]) }
  before_validation do
    self.sku = sku&.strip
    self.barcode = barcode&.gsub(/\D/, '').presence
  end

  # The product's name with the variant's own, plus the option values that name leaves out, so two
  # colors named alike ("Cor") still read apart: "Sofa - Cor Cinza".
  def display_name
    label = [name.presence, *options.values.compact_blank.reject { |value| name.to_s.include?(value) }].compact.join(' ')
    label.present? ? "#{product.name} - #{label}" : product.name
  end

  def effective_price
    on_sale? ? promotional_price : price
  end

  # The promotional price holds now: set, and inside its period when it has one.
  def on_sale?
    return false if promotional_price.nil?

    now = Time.current
    (promotion_starts_at.nil? || now >= promotion_starts_at) && (promotion_ends_at.nil? || now < promotion_ends_at)
  end

  def webhook_data
    slice(:id, :sku, :name, :options, :price, :promotional_price, :stock_quantity, :active, :is_default, *COMMERCE_ATTRIBUTES)
      .merge(on_sale: on_sale?, effective_price: effective_price)
  end

  def low_stock?
    product.keeps_stock? && min_stock.present? && stock_quantity <= min_stock
  end

  # The variant's own image, or the product's first one.
  def display_image
    image.attached? ? image : product.images.first
  end

  # Units that can still be sold, or nil when the stock isn't limited. A kit holds what its components allow;
  # a variant sold to order has no limit.
  def available_quantity
    return if backorder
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

  # The last digit checks the others, weighted 3 and 1 from the right.
  def barcode_is_gtin
    return if barcode.nil?

    digits = barcode.chars.map(&:to_i)
    check = digits.pop
    sum = digits.reverse.each_with_index.sum { |digit, index| index.even? ? digit * 3 : digit }
    errors.add(:barcode, :invalid) unless BARCODE_LENGTHS.include?(barcode.size) && (10 - (sum % 10)) % 10 == check
  end

  def promotion_period_in_order
    return unless promotion_starts_at && promotion_ends_at

    errors.add(:promotion_ends_at, :invalid) if promotion_ends_at <= promotion_starts_at
  end

  def options_are_flat_strings
    valid = options.is_a?(Hash) && options.all? { |key, value| key.is_a?(String) && value.is_a?(String) }
    errors.add(:options, :invalid) unless valid
  end
end
