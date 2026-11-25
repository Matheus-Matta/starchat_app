# Checks a human agent's public message against the assistant's supervision rules.
# Returns the broken rules (empty when it follows them all), or nil when the review failed.
class Cosmos::Supervision::MessageReviewService < Cosmos::BaseTaskService
  RESPONSE_SCHEMA = Cosmos::SupervisionReviewSchema
  # The latest messages are enough to judge one reply, and keep each review cheap.
  CONTEXT_MESSAGES = 20
  RECENT_ORDERS = 3

  def initialize(message:, assistant:)
    @message = message
    @assistant = assistant
    super(account: message.account, conversation_display_id: message.conversation.display_id)
  end

  def perform
    response = make_api_call(
      feature: 'supervision',
      schema: RESPONSE_SCHEMA,
      messages: [
        { role: 'system', content: system_prompt },
        { role: 'user', content: review_input }
      ]
    )
    return if response[:error].present?

    parse(response[:message])
  end

  private

  attr_reader :message, :assistant

  def parse(result)
    return unless result.is_a?(Hash)

    result = result.with_indifferent_access
    violations = Array(result[:violations]).filter_map do |violation|
      next unless violation.is_a?(Hash) && violation['rule'].present?

      { rule: violation['rule'].to_s, explanation: violation['explanation'].to_s }
    end
    better_reply = result[:better_reply].to_s.strip.presence if assistant.supervision_option?(:supervision_better_reply)
    { violations: violations, better_reply: better_reply }
  end

  def system_prompt
    <<~PROMPT
      You supervise the human support agents of a company. You receive the company's supervision rules,
      the latest messages of a conversation and the agent message to review in a separate section.

      Check only the agent message to review, using the earlier messages as context.
      A rule is broken only when the message clearly goes against it. Do not flag style preferences the
      rules don't state, and do not flag a rule that doesn't apply to this message.
      For each broken rule, copy the rule exactly and explain in one short sentence what breaks it.
      When the conversation has a sale, check what the agent says about products, prices, totals, discounts,
      freight and payment against the sale data given; trust that data over the conversation.
      #{better_reply_instruction}
      Write the explanations in #{account.locale_english_name}.
    PROMPT
  end

  def better_reply_instruction
    return 'Leave better_reply empty.' unless assistant.supervision_option?(:supervision_better_reply)

    'When there are violations, write in better_reply how the agent could have sent that message following every rule, ' \
      'in the conversation language.'
  end

  def review_input
    sale = sales_context
    rules = (assistant.supervision_rules + (sale ? [translate('sales_rule')] : [])).map { |rule| "- #{rule}" }.join("\n")
    ["# Supervision rules\n#{rules}", sale, "# Conversation\n#{transcript}", "# Agent message to review\n#{message.content}"]
      .compact.join("\n\n")
  end

  # The cart and orders of the conversation, with the catalog price beside each price the agent set,
  # so a wrong price or an unauthorized discount shows. Nil when the conversation has no sale.
  def sales_context
    return unless account.feature_enabled?('catalog')

    lines = cart_lines + order_lines
    "# Sale in this conversation (catalog data, prices in #{Catalog::CURRENCY})\n#{lines.join("\n")}" if lines.any?
  end

  def cart_lines
    cart = Catalog::Cart.open_for(conversation)
    return [] if cart.nil? || cart.items.empty?

    ['Open cart:', *cart.items.includes(:variant).map { |item| cart_item_line(item) }, "Cart total: #{cart.total}"]
  end

  def cart_item_line(item)
    line = "- #{item.quantity.to_s('F').delete_suffix('.0')} x #{item.name} at #{item.unit_price}"
    # Services and add-ons take the price of their offer rule, so only products are compared with the catalog.
    catalog_price = item.variant&.effective_price if item.kind == 'product'
    catalog_price.present? && catalog_price != item.unit_price ? "#{line} (catalog price #{catalog_price})" : line
  end

  def order_lines
    account.catalog_orders.where(conversation_id: conversation.id).newest_first.limit(RECENT_ORDERS).map do |order|
      "Order ##{order.number}: subtotal #{order.subtotal}, discount #{order.discount}, freight #{order.freight_value}, " \
        "total #{order.total}, status #{order.overall_status}, payment #{order.payment_status}"
    end
  end

  def translate(key)
    I18n.with_locale(account.locale) { I18n.t("cosmos.supervision.#{key}") }
  end

  def transcript
    conversation.messages.where(message_type: [:incoming, :outgoing], private: false)
                .where('id < ?', message.id).reorder(id: :desc).limit(CONTEXT_MESSAGES).includes(:sender).to_a.reverse
                .map { |item| "#{sender_label(item)}: #{item.content}" }.join("\n")
  end

  def sender_label(item)
    return 'Customer' if item.incoming?
    return "Agent (#{item.sender.name})" if item.sender.is_a?(User)

    'Bot'
  end

  def event_name
    'supervision'
  end

  def build_follow_up_context?
    false
  end
end
