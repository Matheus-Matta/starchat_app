# Shared by the catalog sales tools: they answer in JSON so the model reads ids,
# prices and stock exactly as the catalog has them.
class Cosmos::Tools::CatalogBaseTool < Cosmos::Tools::BasePublicTool
  MAX_LISTED_VARIANTS = 20
  # What the model does after each sales step (Catalog::SalesFlowService).
  STEP_NOTES = {
    wait: 'This message, with its buttons or list, was sent and is your whole reply: your own text is not sent. Wait for the customer, ' \
          'who may tap a choice or answer in their own words.',
    ask_document: 'Ask the customer for their CPF or CNPJ for the order, then save it with cosmos--tools--save_customer_document.',
    ask_email: 'Ask the customer for their email for the order, then save it with cosmos--tools--save_customer_email.',
    ask_zip: 'Ask the customer for their CEP. Look it up with cosmos--tools--lookup_zip, tell them the street, district and city found, ' \
             'ask the number and complement, then save it with cosmos--tools--save_customer_address.',
    hand_to_seller: 'The store offers no payment here, so a seller finishes the payment; the sale summary is already in a note for them. ' \
                    'Call cosmos--tools--handoff now with reason_category unsupported_request and reason "Sale ready, only the payment ' \
                    'is missing", and tell the customer in one sentence that a seller will finish the payment with them.',
    placed_without_payment: 'The order was placed without online payment; the message already told the customer a seller will ' \
                            'contact them to arrange the payment. Call cosmos--tools--handoff now with reason_category ' \
                            'unsupported_request and reason "Order placed, the payment is to be arranged", and write nothing else.',
    order_placed: 'The order was placed and its message, which tells the customer to ask for a seller for anything else, was sent. ' \
                  'The conversation is resolved after this reply: write nothing else.',
    payment_link_failed: 'The order was placed but Mercado Pago did not create the link; the message already told the customer the ' \
                         'team sends it. Call cosmos--tools--handoff now with reason_category tool_failure and reason "Order placed, ' \
                         'the payment link failed", and write nothing else.'
  }.freeze

  # A change the catalog refuses goes back to the model as text so it can tell the
  # customer or adjust, instead of failing the whole reply.
  def execute(tool_context, **params)
    result = begin
      super
    rescue CustomExceptions::Catalog::CartError => e
      "Not done: #{e.message}"
    rescue ActiveRecord::RecordInvalid => e
      "Not done: #{e.record.errors.full_messages.to_sentence}"
    end
    # After a sales step sent its message, a refused change is explained in the model's text,
    # so that text goes out instead of standing in for the step message.
    tool_context.state.delete(:catalog_message_id) if result.is_a?(String) && result.start_with?('Not done')
    result
  end

  private

  def catalog_products
    @assistant.account.catalog_products.where(active: true)
  end

  def catalog_variants
    @assistant.account.catalog_variants.where(active: true).joins(:product).where(catalog_products: { active: true })
  end

  # Photos and product cards go out with the reply's text, after it is written (Catalog::ReplyMediaService),
  # so the customer gets them before the text and its buttons.
  def stage_media(tool_context, kind, variants, **details)
    (tool_context.state[:catalog_media] ||= []) << { 'kind' => kind, 'variant_ids' => variants.map(&:id), **details.stringify_keys }
  end

  def in_stock?(variant)
    available = variant.available_quantity
    available.nil? || available.positive?
  end

  # Variants matching the code the customer sent come first, flagged, then in-stock ones;
  # the rest is only counted so the payload stays small.
  def product_payload(product, code_variant_ids: [])
    variants = product.variants.select(&:active).sort_by do |variant|
      [code_variant_ids.include?(variant.id) ? 0 : 1, in_stock?(variant) ? 0 : 1]
    end
    {
      product_id: product.id, name: product.name, type: product.product_type, category: product.category&.path,
      brand: product.brand&.name, unit: product.unit, sold_by: product.sale_method,
      description: ActionController::Base.helpers.strip_tags(product.description).to_s.truncate(300).presence,
      variants: variants.first(MAX_LISTED_VARIANTS).map do |variant|
        variant_payload(variant).merge(code_variant_ids.include?(variant.id) ? { matches_code: true } : {})
      end,
      more_variants: (variants.size - MAX_LISTED_VARIANTS if variants.size > MAX_LISTED_VARIANTS)
    }.compact
  end

  # `price` is what the customer pays; `regular_price` only shows when there is a promotion.
  def variant_payload(variant)
    {
      variant_id: variant.id, sku: variant.sku, name: variant.name.presence, options: variant.options.presence,
      price: variant.effective_price.to_s, regular_price: (variant.price.to_s if variant.on_sale?),
      in_stock: in_stock?(variant)
    }.compact
  end

  # The checkout tools only differ in the step they run.
  def run_flow(tool_context, &)
    conversation = find_conversation(tool_context.state)
    return 'Conversation not found' unless conversation

    run_step(tool_context, conversation, &)
  end

  # Runs a sales step and sends its message at once, so a reply discarded later can't lose
  # an order's confirmation or payment link. The run answers with that message instead of
  # the model's text (Cosmos::Conversation::MessageBuilder), and the model reads what comes next.
  def run_step(tool_context, conversation)
    step = yield Catalog::SalesFlowService.new(conversation: conversation, sender: @assistant)
    tool_context.state[:catalog_message_id] = send_step_reply(tool_context, conversation, step.reply).id if step.reply
    tool_context.state[:resolve_conversation] = true if step.note == :order_placed
    log_tool_usage('sales_step', conversation_id: conversation.id, note: step.note, order_id: step.order&.id)
    { sent_to_customer: step.reply&.dig('content'), order_number: step.order&.number,
      next: STEP_NOTES.fetch(step.note || :wait) }.compact.to_json
  end

  def send_step_reply(tool_context, conversation, reply)
    agent_name = tool_context.context[:current_agent]
    conversation.messages.create!(
      message_type: :outgoing, account_id: conversation.account_id, inbox_id: conversation.inbox_id, sender: @assistant,
      content: reply['content'], content_type: reply['content_type'] || 'text', content_attributes: reply['content_attributes'] || {},
      additional_attributes: agent_name.present? ? { agent_name: agent_name } : {}
    )
  end

  def cart_service(conversation)
    Catalog::CartService.new(conversation: conversation, added_by: 'ai')
  end

  def cart_payload(service)
    cart = service.cart
    {
      items: cart.items.map do |item|
        { item_id: item.id, variant_id: item.variant_id, name: item.name, kind: item.kind, quantity: item.quantity.to_s,
          unit_price: item.unit_price.to_s, parent_item_id: item.parent_item_id }.compact
      end,
      items_total: cart.items_total.to_s,
      delivery: delivery_payload(cart),
      total: cart.total.to_s,
      checkout_step: cart.checkout_step || 'shopping',
      payment_options: Catalog::PaymentOptions.new(cart.account).offered.map { |option| option.slice(:key, :label) },
      offer_next: service.suggestions.map do |suggestion|
        { kind: suggestion[:kind], variant_id: suggestion[:variant].id, name: suggestion[:variant].display_name,
          price: suggestion[:price].to_s, for_variant_id: suggestion[:parent_item].variant_id }
      end
    }
  end

  # Where the order goes and the freight options for it; `chosen` is in the total.
  def delivery_payload(cart)
    {
      address: cart.delivery_address && Catalog.format_address(cart.delivery_address),
      billing_address: cart.billing_address && Catalog.format_address(cart.billing_address),
      customer_document_on_file: cart.customer_document.present?,
      freight_options: cart.freight_options.map do |option|
        { table_id: option['table_id'], name: option['name'], price: option['value'], business_days: option['lead_days'],
          detail: option['detail'], unavailable: option['error'] }.compact
      end,
      chosen: cart.freight&.slice('table_id', 'name', 'value')
    }.compact
  end

  # `status` sums up where the order is: open (the team still confirms it), awaiting_payment (partly paid), awaiting_picking,
  # ready, in_transit, completed or cancelled.
  # `placed_at` is the day in the account's timezone, the one the customer lives in.
  def order_payload(order)
    placed_at = order.created_at.in_time_zone(@assistant.account.reporting_timezone.presence || 'UTC').to_date
    {
      number: order.number, placed_at: placed_at.iso8601, status: order.overall_status, payment: order.payment_status,
      items: order.items.map { |item| { name: item.name, quantity: item.quantity.to_s } },
      freight: order.freight&.slice('name', 'value', 'lead_days'),
      delivery_address: order.delivery_address && Catalog.format_address(order.delivery_address),
      total: order.total.to_s, balance_due: order.balance_due.to_s, payment_method: order.payment_method,
      pay_on_delivery: order.pay_on_delivery, change_for: order.change_for&.to_s, payment_link: order.current_checkout&.dig('url')
    }.compact
  end

  # The freight options for a CEP, when there is no open cart to quote them into.
  def quote_payload(zip_code)
    Catalog::FreightQuoteService.new(account: @assistant.account, zip_code: zip_code).perform.map do |quote|
      { table_id: quote.table.id, name: quote.table.name, price: quote.value&.to_s, business_days: quote.lead_days,
        detail: quote.detail, unavailable: quote.error }.compact
    end
  end
end
