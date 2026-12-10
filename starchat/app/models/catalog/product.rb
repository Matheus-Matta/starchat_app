# What the item is: name, type, category. What is sold and stocked is the variant;
# every product has at least one, and a simple product has just the default one.
# == Schema Information
#
# Table name: catalog_products
#
#  id               :bigint           not null, primary key
#  active           :boolean          default(TRUE), not null
#  description      :text
#  embedding        :vector(1536)
#  metafields       :jsonb            not null
#  name             :string           not null
#  product_type     :string           default("simple"), not null
#  reference        :string
#  sale_method      :string           default("unit"), not null
#  track_stock      :boolean          default(TRUE), not null
#  unit             :string           default("UN"), not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  account_id       :bigint           not null
#  brand_id         :bigint
#  category_id      :bigint
#  service_group_id :bigint
#
# Indexes
#
#  idx_on_account_id_active_product_type_317b764cfb    (account_id,active,product_type)
#  index_catalog_products_on_account_id_and_reference  (account_id,reference) UNIQUE WHERE (reference IS NOT NULL)
#  index_catalog_products_on_brand_id                  (brand_id)
#  index_catalog_products_on_category_id               (category_id)
#  index_catalog_products_on_embedding                 (embedding) USING ivfflat
#  index_catalog_products_on_name                      (name) USING gin
#  index_catalog_products_on_service_group_id          (service_group_id)
#
class Catalog::Product < ApplicationRecord
  self.table_name = 'catalog_products'

  PRODUCT_TYPES = %w[simple variable kit service].freeze
  SALE_METHODS = %w[unit weight fraction].freeze
  UNITS = %w[UN KG G L ML M M2 CX PCT PAR].freeze
  IMAGE_CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze

  belongs_to :account
  belongs_to :category, class_name: 'Catalog::Category', optional: true, inverse_of: :products
  belongs_to :brand, class_name: 'Catalog::Brand', optional: true, inverse_of: :products
  belongs_to :service_group, class_name: 'Catalog::ServiceGroup', optional: true, inverse_of: :services
  has_many :variants, -> { order(:position, :id) }, class_name: 'Catalog::Variant', dependent: :destroy, inverse_of: :product
  has_one :default_variant, -> { where(is_default: true) }, class_name: 'Catalog::Variant', dependent: nil, inverse_of: :product
  has_many :kit_components, class_name: 'Catalog::KitComponent', foreign_key: :kit_id, dependent: :destroy, inverse_of: :kit
  has_many :suggestion_rules, class_name: 'Catalog::Rule', foreign_key: :suggested_product_id, dependent: :destroy,
                              inverse_of: :suggested_product
  has_many :rule_products, class_name: 'Catalog::RuleProduct', dependent: :delete_all
  has_many :coupon_products, class_name: 'Catalog::CouponProduct', dependent: :delete_all
  has_many :payment_discounts, -> { order(:id) }, class_name: 'Catalog::PaymentDiscount', dependent: :delete_all, inverse_of: :product
  has_many_attached :images
  has_neighbors :embedding, normalize: true

  accepts_nested_attributes_for :variants, allow_destroy: true
  accepts_nested_attributes_for :kit_components, allow_destroy: true
  accepts_nested_attributes_for :payment_discounts, allow_destroy: true

  validates :name, presence: true
  validates :product_type, inclusion: { in: PRODUCT_TYPES }
  validates :sale_method, inclusion: { in: SALE_METHODS }
  validates :unit, inclusion: { in: UNITS }
  validates :reference, uniqueness: { scope: :account_id }, allow_nil: true
  validate :validate_default_variant
  validate :related_records_belong_to_account
  validate :images_are_supported

  before_validation :normalize_reference
  before_validation :assign_default_variant
  after_commit { Catalog::MetaCatalogSyncJob.schedule(account) }
  after_commit :index_for_search, on: [:create, :update], if: :search_text_changed?
  after_create_commit { Rails.configuration.dispatcher.dispatch(Events::Types::CATALOG_PRODUCT_CREATED, Time.zone.now, product: self) }
  after_update_commit :dispatch_update_event
  # Variants and kit components are gone after the destroy, so the payload is taken before it.
  before_destroy(prepend: true) { @deleted_webhook_data = webhook_data }
  after_destroy_commit do
    Rails.configuration.dispatcher.dispatch(Events::Types::CATALOG_PRODUCT_DELETED, Time.zone.now, product_data: @deleted_webhook_data)
  end

  scope :ordered, -> { order(:name) }
  scope :services, -> { where(product_type: 'service') }
  scope :goods, -> { where.not(product_type: 'service') }
  # Everything a customer or agent may type to find the product: names, codes, description,
  # variants, category with its parent, and brand.
  SEARCH_DOCUMENT_SQL = <<~SQL.squish.freeze
    unaccent(concat_ws(' ', catalog_products.name, catalog_products.reference, catalog_products.description,
      (SELECT concat_ws(' ', c.name, parent.name) FROM catalog_categories c
        LEFT JOIN catalog_categories parent ON parent.id = c.parent_id WHERE c.id = catalog_products.category_id),
      (SELECT b.name FROM catalog_brands b WHERE b.id = catalog_products.brand_id),
      (SELECT string_agg(concat_ws(' ', v.sku, v.name, v.options::text), ' ') FROM catalog_variants v
        WHERE v.product_id = catalog_products.id)))
  SQL

  # Every word must appear somewhere in the product, ignoring case and accents.
  scope :search, lambda { |query|
    query.to_s.split.reduce(all) do |products, word|
      products.where("#{SEARCH_DOCUMENT_SQL} ILIKE unaccent(?)", "%#{sanitize_sql_like(word)}%")
    end
  }

  PRODUCT_TYPES.each { |type| define_method(:"#{type}?") { product_type == type } }

  # Kits take stock from their components and services never hold any.
  def keeps_stock?
    track_stock && !kit? && !service?
  end

  def stock_quantity
    return variants.select(&:active).sum(&:stock_quantity) if keeps_stock?
    return unless kit? && track_stock

    kit_components.map { |component| (component.variant.stock_quantity / component.quantity).floor }.min
  end

  def webhook_data
    slice(:id, :account_id, :name, :reference, :product_type, :sale_method, :unit, :description, :track_stock, :active,
          :created_at, :updated_at).merge(
            stock_quantity: stock_quantity,
            category: category&.slice(:id, :name),
            brand: brand&.slice(:id, :name),
            service_group: service_group&.slice(:id, :name),
            variants: variants.map(&:webhook_data)
          )
  end

  private

  # A variant change touches the product, so the event also carries price and stock changes.
  def dispatch_update_event
    Rails.configuration.dispatcher.dispatch(Events::Types::CATALOG_PRODUCT_UPDATED, Time.zone.now,
                                            product: self, changed_attributes: previous_changes.except('updated_at'))
  end

  # Cosmos searches the catalog by meaning only when it can sell from it.
  def index_for_search
    Catalog::ProductEmbeddingJob.perform_later(self) if account.feature_enabled?('cosmos_integration')
  end

  def search_text_changed?
    saved_changes.keys.intersect?(%w[name description category_id brand_id])
  end

  def images_are_supported
    errors.add(:images, :invalid) if images.any? { |image| IMAGE_CONTENT_TYPES.exclude?(image.content_type) }
  end

  def normalize_reference
    self.reference = reference.presence&.strip
  end

  def assign_default_variant
    live_variants = variants.reject(&:marked_for_destruction?)
    return if live_variants.empty? || live_variants.any?(&:is_default)

    live_variants.first.is_default = true
  end

  def validate_default_variant
    live_variants = variants.reject(&:marked_for_destruction?)
    return errors.add(:variants, :blank) if live_variants.empty?

    errors.add(:variants, :invalid) if live_variants.count(&:is_default) != 1
  end

  def related_records_belong_to_account
    errors.add(:category, :invalid) if category && category.account_id != account_id
    errors.add(:brand, :invalid) if brand && brand.account_id != account_id
    errors.add(:service_group, :invalid) if service_group && (service_group.account_id != account_id || !service?)
  end
end
