# Ranks products for a search: a SKU or reference that is exactly the code typed first,
# then those with every word in their name or variants, then with every word somewhere in their data,
# then the ones closest in meaning to what was typed. Returns a relation, so callers paginate.
#
# Customers often send only a code, typed their own way ("cód. 4512", "sofa cinza" for
# SOFA-CINZA), so codes are compared ignoring case, accents, spaces and punctuation.
class Catalog::ProductSearchService
  # Cosine distance beyond which a product no longer relates to the query.
  MAX_SEMANTIC_DISTANCE = 0.7
  QUERY_EMBEDDING_TTL = 1.hour
  # Words people put before a code, compared as normalized codes.
  CODE_PREFIXES = %w[cod codigo code ref referencia reference sku item produto product n no numero].freeze
  # Shorter codes would match too much of other SKUs.
  MIN_PARTIAL_CODE_LENGTH = 3
  NORMALIZED_CODE_SQL = "regexp_replace(lower(unaccent(%s)), '[^a-z0-9]', '', 'g')".freeze
  NAME_SQL = <<~SQL.squish.freeze
    unaccent(concat_ws(' ', catalog_products.name, (SELECT string_agg(concat_ws(' ', v.name, v.options::text), ' ')
      FROM catalog_variants v WHERE v.product_id = catalog_products.id)))
  SQL

  # Cosmos sells only active products; the catalog pages pass their own filtered list.
  pattr_initialize [:account!, :query!, { products: nil }]

  def self.search_text(product)
    [
      product.name, product.category&.path, product.brand&.name,
      product.variants.filter_map { |variant| variant.options.values.join(' ').presence }.uniq.join(', ').presence,
      ActionController::Base.helpers.strip_tags(product.description)
    ].compact_blank.join('. ')
  end

  def self.normalize_code(text)
    I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9]/, '')
  end

  def perform
    exact_ids = exact_code_product_ids.to_sql
    found_ids = scope.where(id: scope.search(query).select(:id)).or(scope.where(id: partial_code_variants.select(:product_id)))
                     .or(scope.where(id: exact_code_product_ids)).select(:id).to_sql
    exact_first = "CASE WHEN catalog_products.id IN (#{exact_ids}) THEN 0 WHEN #{name_match_sql} THEN 1 " \
                  "WHEN catalog_products.id IN (#{found_ids}) THEN 2 ELSE 3 END"
    vector = query_vector
    return scope.where("catalog_products.id IN (#{found_ids})").order(Arel.sql("#{exact_first}, catalog_products.name")) unless vector

    distance = ActiveRecord::Base.sanitize_sql_array(['(catalog_products.embedding <=> ?::vector)', vector])
    scope.where("catalog_products.id IN (#{found_ids}) OR #{distance} < ?", MAX_SEMANTIC_DISTANCE)
         .order(Arel.sql("#{exact_first}, #{distance} NULLS LAST, catalog_products.name"))
  end

  # Variants whose SKU is exactly a code in the query.
  def exact_code_variants
    variants_matching("#{format(NORMALIZED_CODE_SQL, 'catalog_variants.sku')} IN (:codes)", codes: codes.presence || [''])
  end

  # Ids of the products a code in the query names exactly: by a variant SKU or by the product reference.
  def exact_code_product_ids
    by_reference = scope.where("#{format(NORMALIZED_CODE_SQL, 'catalog_products.reference')} IN (:codes)", codes: codes.presence || [''])
    scope.where(id: exact_code_variants.select(:product_id)).or(scope.where(id: by_reference.select(:id))).select(:id)
  end

  private

  # The query as a code, and each word with a digit in it, without the words that announce a code.
  def codes
    @codes ||= begin
      words = query.to_s.split(/[\s:#,;]+/).reject { |word| CODE_PREFIXES.include?(self.class.normalize_code(word)) }
      [words.join, *words.grep(/\d/)].map { |word| self.class.normalize_code(word) }.compact_blank.uniq
    end
  end

  # Every word of the query in the product or variant names and options, ignoring case and accents.
  def name_match_sql
    words = query.to_s.split.presence || ['']
    conditions = words.map do |word|
      ActiveRecord::Base.sanitize_sql_array(["#{NAME_SQL} ILIKE unaccent(?)", "%#{ActiveRecord::Base.sanitize_sql_like(word)}%"])
    end
    "(#{conditions.join(' AND ')})"
  end

  # A code with a digit inside a longer SKU or reference, like 4512 in PROD-4512-AZ.
  def partial_code_variants
    patterns = codes.select { |code| code.length >= MIN_PARTIAL_CODE_LENGTH && code.match?(/\d/) }
                    .map { |code| "%#{ActiveRecord::Base.sanitize_sql_like(code)}%" }
    return Catalog::Variant.none if patterns.empty?

    sku = format(NORMALIZED_CODE_SQL, 'catalog_variants.sku')
    reference = format(NORMALIZED_CODE_SQL, 'catalog_products.reference')
    variants_matching("#{sku} LIKE ANY (ARRAY[:patterns]) OR #{reference} LIKE ANY (ARRAY[:patterns])", patterns: patterns)
  end

  def variants_matching(condition, **values)
    Catalog::Variant.joins(:product).where(product_id: scope.select(:id)).where(condition, **values)
  end

  def scope
    products || account.catalog_products.where(active: true)
  end

  # Products are only embedded while Cosmos is on, and a provider outage falls back to the words alone.
  # The query's embedding is cached so paging through results doesn't embed it again.
  def query_vector
    return unless account.catalog_products.where.not(embedding: nil).exists?

    embedding = Rails.cache.fetch(['catalog_search_embedding', account.id, query.squish.downcase], expires_in: QUERY_EMBEDDING_TTL) do
      Cosmos::Llm::EmbeddingService.new(account: account).get_embedding(query)
    end
    "[#{embedding.join(',')}]"
  rescue Cosmos::Llm::EmbeddingService::EmbeddingsError
    nil
  end
end
