# Checks the public messages a human agent sent in a row, in one call, against the assistant's
# supervision rules. Returns each message that broke a rule with its review (empty when all
# follow them), or nil when the review failed.
class Cosmos::Supervision::MessageReviewService < Cosmos::BaseTaskService
  RESPONSE_SCHEMA = Cosmos::SupervisionReviewSchema
  # The messages before the reviewed ones are enough context, and keep each review cheap.
  CONTEXT_MESSAGES = 20
  RECENT_ORDERS = 3

  # An agent's own words. Campaign, automation, catalog (`catalog_generated`: cart summary, products,
  # photos, payment link) and integration messages (a meeting started) carry a user as sender, but no
  # agent wrote them; a deleted message only keeps a placeholder.
  def self.reviewable?(message)
    message.outgoing? && !message.private? && message.sender.is_a?(User) && message.content_type == 'text' && message.content.present? &&
      message.additional_attributes&.dig('campaign_id').blank? &&
      message.content_attributes.to_h.values_at('automation_rule_id', 'catalog_generated', 'deleted').none?(&:present?)
  end

  # `messages`: the agent messages to review, oldest first, all of one conversation.
  def initialize(messages:, assistant:)
    @reviewed_messages = messages
    @assistant = assistant
    super(account: messages.first.account, conversation_display_id: messages.first.conversation.display_id)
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

  attr_reader :reviewed_messages, :assistant

  def parse(result)
    return unless result.is_a?(Hash)

    Array(result.with_indifferent_access[:messages]).each_with_object({}) do |reviewed, reviews|
      next unless reviewed.is_a?(Hash)

      message = reviewed_messages[reviewed['number'].to_i - 1] if reviewed['number'].to_i.positive?
      violations = violations_from(reviewed['violations'])
      next if message.nil? || violations.empty?

      review = reviews[message] ||= { violations: [], better_reply: nil }
      review[:violations] += violations
      review[:better_reply] ||= reviewed['better_reply'].to_s.strip.presence if assistant.supervision_option?(:supervision_better_reply)
    end
  end

  def violations_from(violations)
    Array(violations).filter_map do |violation|
      next unless violation.is_a?(Hash) && violation['rule'].present?

      { rule: violation['rule'].to_s, explanation: violation['explanation'].to_s }
    end
  end

  def system_prompt
    <<~PROMPT
      You supervise the human support agents of a company. You receive the company's supervision rules
      and the latest messages of a conversation, where each agent message to review is marked
      [Agent message N].

      Check only the marked messages, each one on its own, using the other messages as context.
      A rule is broken only when the message clearly goes against it. Do not flag style preferences the
      rules don't state, and do not flag a rule that doesn't apply to that message.
      List only the marked messages that break a rule, with their number. For each broken rule, copy
      the rule exactly and explain in one short sentence what breaks it.
      When the conversation has a sale, check what the agent says about products, prices, totals, discounts,
      freight and payment against the sale data given; trust that data over the conversation.
      #{better_reply_instruction}
      Write the explanations in #{account.locale_english_name}.
    PROMPT
  end

  def better_reply_instruction
    return 'Leave better_reply empty.' unless assistant.supervision_option?(:supervision_better_reply)

    'For each message you list, write in better_reply how the agent could have sent it following every rule, ' \
      'in the conversation language.'
  end

  def review_input
    sale = sales_context
    rules = (assistant.supervision_rules + (sale ? [translate('sales_rule')] : [])).map { |rule| "- #{rule}" }.join("\n")
    ["# Supervision rules\n#{rules}", sale, "# Conversation\n#{transcript}"].compact.join("\n\n")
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

  # The messages before the reviewed ones, then everything from the first reviewed to the last.
  def transcript
    public_messages = conversation.messages.where(message_type: [:incoming, :outgoing], private: false).includes(:sender)
    first_id = reviewed_messages.first.id
    earlier = public_messages.where('messages.id < ?', first_id).reorder(id: :desc).limit(CONTEXT_MESSAGES).to_a.reverse
    reviewed = public_messages.where(id: first_id..reviewed_messages.last.id).reorder(:id).to_a
    (earlier + reviewed).map { |item| transcript_line(item) }.join("\n")
  end

  def transcript_line(item)
    index = reviewed_messages.index(item)
    label = index ? "[Agent message #{index + 1}] #{sender_label(item)}" : sender_label(item)
    "#{label}: #{item.content}"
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
