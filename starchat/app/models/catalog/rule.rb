# Suggests a product alongside others: a service (assembly, extended warranty), an
# essential item or an add-on. A rule is either by category (subcategories included,
# with an optional price range on the default variant) or by chosen products. For
# each suggested product the first active matching rule, by position, wins.
# == Schema Information
#
# Table name: catalog_rules
#
#  id                   :bigint           not null, primary key
#  active               :boolean          default(TRUE), not null
#  automatic            :boolean          default(FALSE), not null
#  kind                 :string           not null
#  position             :integer          default(10), not null
#  price                :decimal(14, 2)
#  price_max            :decimal(14, 2)
#  price_min            :decimal(14, 2)
#  scope                :string           default("category"), not null
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
#  suggested_product_id :bigint           not null
#
# Indexes
#
#  index_catalog_rules_on_account_id            (account_id)
#  index_catalog_rules_on_suggested_product_id  (suggested_product_id)
#
class Catalog::Rule < ApplicationRecord
  self.table_name = 'catalog_rules'

  KINDS = %w[service essential addon].freeze
  SCOPES = %w[category product].freeze

  belongs_to :account
  belongs_to :suggested_product, class_name: 'Catalog::Product', inverse_of: :suggestion_rules
  has_many :rule_categories, class_name: 'Catalog::RuleCategory', dependent: :delete_all, inverse_of: :rule
  has_many :categories, through: :rule_categories
  has_many :rule_products, class_name: 'Catalog::RuleProduct', dependent: :delete_all, inverse_of: :rule
  has_many :products, through: :rule_products

  validates :kind, inclusion: { in: KINDS }
  validates :scope, inclusion: { in: SCOPES }
  validates :price, :price_min, :price_max, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validate :suggested_product_matches_kind
  validate :automatic_only_for_services
  validate :validate_criteria
  validate :related_records_belong_to_account

  scope :ordered, -> { order(:position, :created_at) }

  def applies_to?(product, descendant_category_ids)
    return product_ids.include?(product.id) if scope == 'product'

    in_categories = category_ids.empty? || descendant_category_ids.include?(product.category_id)
    in_categories && within_price_range?(product.default_variant&.price)
  end

  private

  def within_price_range?(price)
    return true if price_min.nil? && price_max.nil?
    return false if price.nil?

    (price_min.nil? || price >= price_min) && (price_max.nil? || price <= price_max)
  end

  def suggested_product_matches_kind
    return if suggested_product.nil?

    errors.add(:suggested_product, :invalid) if (kind == 'service') != suggested_product.service?
  end

  # Essentials and add-ons are the customer's choice; only a service can come with the product.
  def automatic_only_for_services
    errors.add(:automatic, :invalid) if automatic && kind != 'service'
  end

  # A rule without criteria would apply to the whole catalog.
  def validate_criteria
    if scope == 'product'
      errors.add(:products, :blank) if products.empty?
    elsif categories.empty? && price_min.nil? && price_max.nil?
      errors.add(:categories, :blank)
    end
  end

  def related_records_belong_to_account
    records = [suggested_product, *categories, *products].compact
    errors.add(:base, :invalid) if records.any? { |record| record.account_id != account_id }
  end
end
