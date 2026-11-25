# What the store sells and how it delivers, for questions about the catalog as a whole:
# categories, brands, services, what is offered with what and the delivery areas.
class Cosmos::Tools::CatalogOverviewTool < Cosmos::Tools::CatalogBaseTool
  read_only!

  # Each list stops here so a large catalog doesn't fill the model context; `more` counts the rest.
  MAX_LISTED = 50
  MAX_ZIP_RANGES = 20

  description 'Get an overview of the store: product categories with how many products each has, brands, services with ' \
              'prices, what is offered with what, and the freight tables with the areas and distances they deliver to. ' \
              'Long lists are cut, with how many were left out in `more`; search the products for the rest.'

  def perform(_tool_context)
    account = @assistant.account
    @category_paths = category_paths(account)
    {
      categories: capped(categories(account)), brands: capped(account.catalog_brands.where(active: true).ordered.pluck(:name)),
      services: capped(catalog_products.services.includes(:default_variant).ordered.map do |service|
        { product_id: service.id, name: service.name, price: service.default_variant&.effective_price&.to_s }
      end),
      offered_together: capped(offered_together(account)), freight_tables: freight_tables(account)
    }.to_json
  end

  private

  def capped(list, limit = MAX_LISTED)
    list.size > limit ? { list: list.first(limit), more: list.size - limit } : list
  end

  # "Parent > Child" for every category, from one query.
  def category_paths(account)
    categories = account.catalog_categories.to_a.index_by(&:id)
    path = lambda do |category|
      parent = categories[category.parent_id]
      [parent && path.call(parent), category.name].compact.join(Catalog::Category::PATH_SEPARATOR)
    end
    categories.transform_values(&path)
  end

  def categories(account)
    counts = catalog_products.group(:category_id).count
    account.catalog_categories.where(active: true).map { |category| { name: @category_paths[category.id], products: counts[category.id].to_i } }
           .sort_by { |category| category[:name] }
  end

  def offered_together(account)
    account.catalog_rules.where(active: true, suggested_product_id: catalog_products.select(:id)).includes(:suggested_product, :rule_categories, :products).map do |rule|
      targets = rule.scope == 'product' ? rule.products.map(&:name) : rule.rule_categories.map { |link| @category_paths[link.category_id] }
      { kind: rule.kind, offered: rule.suggested_product.name, with: targets.presence || 'any product', price: rule.price&.to_s }.compact
    end
  end

  def freight_tables(account)
    account.catalog_freight_tables.where(active: true).includes(:zip_ranges).ordered.map do |table|
      coverage = if table.distance?
                   { from_zip: table.origin_zip, up_to_km: table.max_distance_km&.to_s, price_per_km: table.price_per_km.to_s,
                     fixed_fee: table.fixed_fee.to_s, minimum: table.min_value.to_s }
                 else
                   { zip_ranges: capped(table.zip_ranges.map { |range| zip_range_text(range) }, MAX_ZIP_RANGES) }
                 end
      { name: table.name, kind: table.kind, business_days: table.lead_days, **coverage }.compact
    end
  end

  # "Grande SP 01000000-09999999 39.9"
  def zip_range_text(range)
    [range.label.presence, "#{range.zip_start}-#{range.zip_end}", range.value.to_s].compact.join(' ')
  end
end
