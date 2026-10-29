# What to offer alongside a product: services, essential items and add-ons from the
# account's rules. Each suggested product appears once, priced by its first matching
# rule or by its own default variant.
class Catalog::SuggestionsService
  pattr_initialize [:product!]

  def perform
    return [] if product.service?

    seen = Set.new
    active_rules.each_with_object([]) do |rule, suggestions|
      next if seen.include?(rule.suggested_product_id) || rule.suggested_product_id == product.id
      next unless rule.applies_to?(product, descendant_category_ids_for(rule))

      variant = rule.suggested_product.default_variant
      next unless variant&.active

      seen << rule.suggested_product_id
      suggestions << { kind: rule.kind, product: rule.suggested_product, variant: variant, price: rule.price || variant.effective_price, rule: rule }
    end
  end

  private

  def active_rules
    product.account.catalog_rules.where(active: true)
           .joins(:suggested_product).where(catalog_products: { active: true })
           .includes(:categories, :products, suggested_product: :default_variant)
           .order(:kind, 'catalog_products.name', :position, :created_at)
  end

  def descendant_category_ids_for(rule)
    @descendant_category_ids ||= {}
    @descendant_category_ids[rule.category_ids] ||= Catalog::Category.with_descendant_ids(rule.category_ids)
  end
end
