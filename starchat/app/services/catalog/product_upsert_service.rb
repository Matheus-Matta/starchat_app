# Creates or updates one product from a flat payload shared by the bulk API and the
# spreadsheet import. The product is matched by reference, or by any of its SKUs when
# it has none; only the keys present in the payload are changed.
class Catalog::ProductUpsertService
  PRODUCT_ATTRIBUTES = %w[reference name product_type sale_method unit description track_stock active metafields].freeze
  VARIANT_ATTRIBUTES = ['sku', 'name', 'options', 'price', 'promotional_price', 'stock_quantity', 'active', 'is_default', 'position',
                        *Catalog::Variant::COMMERCE_ATTRIBUTES].freeze

  pattr_initialize [:account!, :attributes!]

  def perform
    payload = attributes.to_h.deep_stringify_keys
    product = find_product(payload) || account.catalog_products.new

    Catalog::Product.transaction do
      product.assign_attributes(payload.slice(*PRODUCT_ATTRIBUTES))
      product.category = category_for(payload['category']) if payload.key?('category')
      product.brand = brand_for(payload['brand']) if payload.key?('brand')
      assign_variants(product, payload['variants']) if payload['variants']
      assign_kit_components(product, payload['kit_components']) if payload.key?('kit_components')
      product.save!
    end

    Catalog::ImageImportJob.perform_later(product, payload['image_urls']) if payload['image_urls'].present?
    import_variant_images(product, payload['variants'])
    product
  end

  private

  def find_product(payload)
    return account.catalog_products.find_by(reference: payload['reference'].strip) if payload['reference'].present?

    skus = Array(payload['variants']).pluck('sku').compact_blank
    Catalog::Variant.find_by(account_id: account.id, sku: skus)&.product if skus.any?
  end

  def category_for(path)
    Catalog::Category.find_or_create_by_path!(account, path) if path.present?
  end

  def brand_for(name)
    return if name.blank?

    account.catalog_brands.where('LOWER(name) = ?', name.strip.downcase).first || account.catalog_brands.create!(name: name.strip)
  end

  def assign_variants(product, variants)
    variants.each do |variant_payload|
      sku = variant_payload['sku'].to_s.strip
      variant = product.variants.find { |existing| existing.sku == sku } || product.variants.build(account: account)
      variant.assign_attributes(variant_payload.slice(*VARIANT_ATTRIBUTES))
      product.variants.each { |other| other.is_default = false if other != variant } if variant.is_default
    end
  end

  def import_variant_images(product, variants)
    Array(variants).each do |variant_payload|
      next if variant_payload['image_source_url'].blank?

      variant = product.variants.find { |existing| existing.sku == variant_payload['sku'].to_s.strip }
      Catalog::ImageImportJob.perform_later(variant, [variant_payload['image_source_url']])
    end
  end

  def assign_kit_components(product, components)
    wanted = Array(components).to_h do |component|
      [Catalog::Variant.find_by!(account_id: account.id, sku: component['sku'].to_s.strip), component['quantity'].presence || 1]
    end

    product.kit_components.each { |component| component.mark_for_destruction unless wanted.key?(component.variant) }
    wanted.each do |variant, quantity|
      existing = product.kit_components.find { |component| component.variant_id == variant.id }
      existing ? existing.quantity = quantity : product.kit_components.build(account: account, variant: variant, quantity: quantity)
    end
  end
end
