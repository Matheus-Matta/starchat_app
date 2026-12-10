# A discount the agent applies to a cart by its code: a percentage or a fixed amount off the
# eligible items, or the freight for free. When and to whom it holds is checked by
# Catalog::CouponService, on the cart and again when the cart becomes an order.
# == Schema Information
#
# Table name: catalog_coupons
#
#  id                       :bigint           not null, primary key
#  active                   :boolean          default(TRUE), not null
#  code                     :string           not null
#  description              :text
#  discount_type            :string           default("percentage"), not null
#  end_time                 :string
#  ends_at                  :datetime
#  exclude_promotional      :boolean          default(FALSE), not null
#  first_order_only         :boolean          default(FALSE), not null
#  max_item_price           :decimal(14, 2)
#  max_quantity             :decimal(14, 3)
#  max_subtotal             :decimal(14, 2)
#  min_item_price           :decimal(14, 2)
#  min_quantity             :decimal(14, 3)
#  min_subtotal             :decimal(14, 2)
#  name                     :string           not null
#  product_scope            :string           default("all"), not null
#  start_time               :string
#  starts_at                :datetime
#  usage_limit              :integer
#  usage_limit_per_customer :integer
#  value                    :decimal(14, 2)   default(0.0), not null
#  weekdays                 :jsonb            not null
#  created_at               :datetime         not null
#  updated_at               :datetime         not null
#  account_id               :bigint           not null
#
# Indexes
#
#  index_catalog_coupons_on_account_id_and_code  (account_id,code) UNIQUE
#
class Catalog::Coupon < ApplicationRecord
  self.table_name = 'catalog_coupons'

  DISCOUNT_TYPES = %w[percentage fixed_amount free_shipping].freeze
  PRODUCT_SCOPES = %w[all products categories].freeze
  CODE_FORMAT = /\A[A-Z0-9_-]+\z/
  TIME_FORMAT = /\A([01]\d|2[0-3]):[0-5]\d\z/
  WEEKDAYS = (0..6).to_a.freeze

  belongs_to :account
  has_many :coupon_products, class_name: 'Catalog::CouponProduct', dependent: :delete_all, inverse_of: :coupon, autosave: true
  has_many :coupon_categories, class_name: 'Catalog::CouponCategory', dependent: :delete_all, inverse_of: :coupon, autosave: true
  has_many :carts, class_name: 'Catalog::Cart', dependent: :nullify, inverse_of: :coupon
  has_many :orders, class_name: 'Catalog::Order', dependent: :nullify, inverse_of: :coupon

  validates :code, presence: true, format: { with: CODE_FORMAT }, uniqueness: { scope: :account_id }
  validates :name, presence: true
  validates :discount_type, inclusion: { in: DISCOUNT_TYPES }
  validates :value, numericality: { greater_than: 0 }, unless: :free_shipping?
  validates :value, numericality: { less_than_or_equal_to: 100 }, if: -> { discount_type == 'percentage' }
  validates :product_scope, inclusion: { in: PRODUCT_SCOPES }
  validates :start_time, :end_time, format: { with: TIME_FORMAT }, allow_blank: true
  validates :usage_limit, :usage_limit_per_customer, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :min_subtotal, :max_subtotal, :min_quantity, :max_quantity, :min_item_price, :max_item_price,
            numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validate :limits_in_order
  validate :weekdays_are_days
  validate :scope_has_targets
  validate :targets_not_both_included_and_excluded
  validate :targets_belong_to_account

  before_validation { self.code = code&.strip&.upcase }
  before_validation do
    self.start_time = start_time.presence
    self.end_time = end_time.presence
  end

  scope :ordered, -> { order(:name) }

  def free_shipping?
    discount_type == 'free_shipping'
  end

  # Orders that used it; a cancelled one gives the use back.
  def uses
    orders.where.not(status: 'cancelled')
  end

  def product_ids
    target_ids(coupon_products, :product_id, excluded: false)
  end

  def excluded_product_ids
    target_ids(coupon_products, :product_id, excluded: true)
  end

  def category_ids
    target_ids(coupon_categories, :category_id, excluded: false)
  end

  def excluded_category_ids
    target_ids(coupon_categories, :category_id, excluded: true)
  end

  def product_ids=(ids)
    replace_targets(coupon_products, :product_id, ids, excluded: false)
  end

  def excluded_product_ids=(ids)
    replace_targets(coupon_products, :product_id, ids, excluded: true)
  end

  def category_ids=(ids)
    replace_targets(coupon_categories, :category_id, ids, excluded: false)
  end

  def excluded_category_ids=(ids)
    replace_targets(coupon_categories, :category_id, ids, excluded: true)
  end

  private

  def target_ids(links, key, excluded:)
    links.reject(&:marked_for_destruction?).select { |link| link.excluded == excluded }.pluck(key)
  end

  def replace_targets(links, key, ids, excluded:)
    ids = Array(ids).compact_blank.map(&:to_i).uniq
    current = links.select { |link| link.excluded == excluded }
    current.each { |link| link.mark_for_destruction unless ids.include?(link[key]) }
    (ids - current.map { |link| link[key] }).each { |id| links.build(key => id, :excluded => excluded) }
  end

  def limits_in_order
    { min_subtotal: :max_subtotal, min_quantity: :max_quantity, min_item_price: :max_item_price, starts_at: :ends_at }.each do |min, max|
      errors.add(max, :invalid) if self[min] && self[max] && self[max] < self[min]
    end
  end

  def weekdays_are_days
    errors.add(:weekdays, :invalid) unless weekdays.is_a?(Array) && weekdays.all? { |day| WEEKDAYS.include?(day) }
  end

  def scope_has_targets
    errors.add(:product_ids, :blank) if product_scope == 'products' && product_ids.empty?
    errors.add(:category_ids, :blank) if product_scope == 'categories' && category_ids.empty?
  end

  def targets_not_both_included_and_excluded
    errors.add(:excluded_product_ids, :invalid) if product_ids.intersect?(excluded_product_ids)
    errors.add(:excluded_category_ids, :invalid) if category_ids.intersect?(excluded_category_ids)
  end

  def targets_belong_to_account
    product_ids = coupon_products.reject(&:marked_for_destruction?).map(&:product_id)
    category_ids = coupon_categories.reject(&:marked_for_destruction?).map(&:category_id)
    valid = Catalog::Product.where(id: product_ids, account_id: account_id).count == product_ids.size &&
            Catalog::Category.where(id: category_ids, account_id: account_id).count == category_ids.size
    errors.add(:base, :invalid) unless valid
  end
end
