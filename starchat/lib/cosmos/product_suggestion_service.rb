# Suggests the catalog product that best fits the conversation, written as a reply the agent
# can send. A first call turns the conversation into search terms, the catalog search finds the
# products for them, and a second call picks among those only, so it never offers what the
# catalog lacks.
class Cosmos::ProductSuggestionService < Cosmos::BaseTaskService
  TERMS_SCHEMA = Cosmos::ProductSearchTermsSchema
  MAX_TERMS = 3
  MAX_TERM_LENGTH = 40
  RESULTS_PER_TERM = 6
  MAX_VARIANTS = 10
  NO_MATCH = 'NO_MATCH'.freeze

  pattr_initialize [:account!, :conversation_display_id!]

  def perform
    return { error: I18n.t('cosmos.product_suggestion.no_customer_messages') } unless conversation.messages.incoming.exists?

    terms = search_terms
    return terms if terms.is_a?(Hash)

    candidates = candidate_products(terms)
    return no_match if candidates.empty?

    response = make_api_call(
      feature: 'editor',
      messages: [
        { role: 'system', content: system_prompt },
        { role: 'user', content: "#Conversation\n\n#{formatted_conversation}\n\n#Catalog products\n\n#{candidates.to_json}" }
      ]
    )
    return response if response[:error]

    response[:message].to_s.strip == NO_MATCH ? no_match : response
  end

  private

  # The terms, or the error of the call that should have found them.
  def search_terms
    response = make_api_call(
      feature: 'editor', schema: TERMS_SCHEMA,
      messages: [
        { role: 'system', content: 'List what the customer in this conversation wants to buy as short terms to search a store catalog with. ' \
                                   'Use the words a catalog would have, in the conversation language, without greetings or filler words.' },
        { role: 'user', content: formatted_conversation }
      ]
    )
    return response if response[:error]

    message = response[:message]
    terms = message.is_a?(Hash) ? message.with_indifferent_access[:terms] : []
    return [] unless terms.is_a?(Array)

    terms.grep(String).map(&:strip).select { |term| term.length.between?(1, MAX_TERM_LENGTH) }.uniq.first(MAX_TERMS)
  end

  def candidate_products(terms)
    products = terms.flat_map do |term|
      Catalog::ProductSearchService.new(account: account, query: term).perform.includes(:category, :brand, :variants).limit(RESULTS_PER_TERM).to_a
    end
    products.uniq.filter_map { |product| product_payload(product) }
  end

  # `price` is what the customer pays; `regular_price` only shows when there is a promotion.
  def product_payload(product)
    variants = product.variants.lazy.select { |variant| variant.active? && variant_in_stock?(variant) }.first(MAX_VARIANTS)
    return if variants.empty?

    {
      name: product.name, category: product.category&.path, brand: product.brand&.name,
      description: ActionController::Base.helpers.strip_tags(product.description).to_s.truncate(200).presence,
      variants: variants.map do |variant|
        { name: variant.name.presence, options: variant.options.presence, price: variant.effective_price.to_s,
          regular_price: (variant.price.to_s if variant.promotional_price) }.compact
      end
    }.compact
  end

  def variant_in_stock?(variant)
    available = variant.available_quantity
    available.nil? || available.positive?
  end

  def formatted_conversation
    @formatted_conversation ||= LlmFormatter::ConversationLlmFormatter.new(conversation).format(token_limit: TOKEN_LIMIT)
  end

  def no_match
    { error: I18n.t('cosmos.product_suggestion.no_match') }
  end

  def system_prompt
    <<~PROMPT
      You help a sales agent offer the right product to a customer in a chat.
      You receive the conversation and a list of products from the store's catalog, with their variants and prices in #{Catalog::CURRENCY}.

      Pick the product that best fits what the customer wants, and at most one alternative when it really helps.
      Then write the message the agent will send:
      - Short and conversational, in the customer's language, without greetings or sign-offs.
      - Name the product and the variant that fits, with its price formatted as money (for example R$ 1.299,90).
      - Say in one sentence why it fits what the customer asked.
      - Mention the promotion when the variant has a regular_price.
      - End with a question that moves the sale forward.

      Rules:
      - Offer only products and variants from the list.
      - Never invent features, prices, deadlines or links that are not in the data.
      - If no product in the list fits what the customer wants, output exactly #{NO_MATCH}.

      Output only the message.
    PROMPT
  end

  def event_name
    'product_suggestion'
  end

  def use_account_openai_hook?
    true
  end
end
