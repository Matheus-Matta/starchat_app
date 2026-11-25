# What to offer alongside a product: services, essential items and add-ons from the
# account's rules. Each suggested product appears once, priced by its first matching
# rule or by its own default variant.
class Catalog::SuggestionsService
  pattr_initialize [:product!, { rules: nil }]

  # The active rules of the account, each with the categories it reaches, loaded once to
  # suggest for several products (the products of a cart).
  def self.rules_for(account)
    descendants = Hash.new { |cache, ids| cache[ids] = Catalog::Category.with_descendant_ids(ids) }
    account.catalog_rules.where(active: true)
           .joins(:suggested_product).where(catalog_products: { active: true })
           .includes(:categories, :products, suggested_product: :default_variant)
           .order(:kind, 'catalog_products.name', :position, :created_at)
           .map { |rule| [rule, rule.category_ids.empty? ? Set.new : descendants[rule.category_ids]] }
  end

  def perform
    return [] if product.service?

    seen = Set.new
    (rules || self.class.rules_for(product.account)).each_with_object([]) do |(rule, category_ids), suggestions|
      next if seen.include?(rule.suggested_product_id) || rule.suggested_product_id == product.id
      next unless rule.applies_to?(product, category_ids)

      variant = rule.suggested_product.default_variant
      next unless variant&.active

      seen << rule.suggested_product_id
      suggestions << { kind: rule.kind, product: rule.suggested_product, variant: variant, price: rule.price || variant.effective_price, rule: rule }
    end
  end
end
