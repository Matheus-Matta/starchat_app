# The sale Cosmos runs on WhatsApp, always in the same steps (Cart::CHECKOUT_STEPS):
#
#   shopping → details the account requires (CPF/CNPJ, email) and address (confirm button) → freight (list) → review (summary + payment button)
#   → payment (Pix, card, on delivery) → delivery_method (list, when paying on delivery)
#
# When no freight table delivers to the address, the sale skips the freight list and goes on
# with the freight to be arranged by a seller after the order. When the distance service
# fails to quote a table, the address is confirmed again later instead.
#
# A placed order ends the sale: the conversation is resolved after its message.
#
# A step only follows the one before it. Each returns a Step: the message the customer
# gets, so buttons and texts are the same every time, and a note telling the model what
# to do when the step needs the customer to type something instead.
class Catalog::SalesFlowService
  Step = Struct.new(:reply, :note, :order, keyword_init: true)

  # The ids of the buttons and list rows, as the customer's tap comes back as their title.
  CONFIRM_ADDRESS = 'confirm_address'.freeze
  CHANGE_ADDRESS = 'change_address'.freeze
  GO_TO_PAYMENT = 'go_to_payment'.freeze
  MAX_LIST_ROWS = 10

  pattr_initialize [:conversation!, :sender!]

  def cart
    @cart ||= Catalog::Cart.open_for(conversation)
  end

  # The customer wants to finish: their document, then their address to confirm.
  def start
    raise flow_error(:empty_cart) if cart.nil? || cart.items.empty?

    Catalog::CartDeliveryService.new(cart: cart).refresh
    cart.update!(checkout_step: 'address')
    address_step
  end

  # What the address step asks now: the customer details the account requires, then the address.
  # After saving one of them it moves on from here.
  def address_step
    require_step!('address')
    detail = cart.missing_customer_detail
    return Step.new(note: :"ask_#{detail}") if detail
    return Step.new(note: :ask_zip) unless cart.delivery_address

    Step.new(reply: buttons(t('confirm_address', address: Catalog.format_address(cart.delivery_address)),
                            [[CONFIRM_ADDRESS, t('confirm_address_button')], [CHANGE_ADDRESS, t('change_address_button')]]))
  end

  def confirm_address
    require_step!('address')
    raise flow_error(:no_address) unless cart.delivery_address && cart.missing_customer_detail.nil?

    quoted = Catalog::CartDeliveryService.new(cart: cart).refresh.freight_options
    options = quoted.select { |option| option['value'] }
    # A table the distance service failed to quote may still deliver: the freight is quoted again, not left to a seller.
    raise flow_error(:freight_retry) if options.empty? && quoted.any? { |option| option['retryable'] }

    if options.empty?
      cart.update!(freight: { 'name' => t('freight_to_arrange'), 'value' => '0', 'to_arrange' => true }, checkout_step: 'review')
      return review_step
    end

    cart.update!(checkout_step: 'freight')
    Step.new(reply: list(t('choose_freight'), t('freight_button'), options.first(MAX_LIST_ROWS).map do |option|
      ["freight:#{option['table_id']}", option['name'], freight_detail(option)]
    end))
  end

  # By the name the customer tapped, or the table id.
  def choose_freight(choice)
    require_step!('freight', 'review')
    option = pick(cart.freight_options.select { |item| item['value'] }, choice) { |item| [item['table_id'], item['name']] }
    raise flow_error(:unknown_option, option: choice, options: cart.freight_options.filter_map { |item| item['name'] }.join(', ')) unless option

    Catalog::CartDeliveryService.new(cart: cart).choose(option['table_id'])
    cart.update!(checkout_step: 'review')
    review_step
  end

  # When the sale offers no payment (no Mercado Pago and the account doesn't place orders without
  # it), the seller takes the payment: the sale is ready for them in a note, written once when the
  # sale leaves the summary.
  def go_to_payment
    # Locked so two taps at once can't both leave the summary and write the note twice.
    leaving_summary = Catalog::Cart.transaction do
      cart&.lock!
      require_step!('review', 'payment')
      leaving = cart.checkout_step == 'review'
      cart.update!(checkout_step: 'payment')
      leaving
    end
    options = payment_options.offered
    if options.empty?
      # No button to tap: the order is placed for a seller to arrange the payment, or a seller takes the sale.
      return placed_without_payment if conversation.account.catalog_place_order_without_payment

      hand_to_seller if leaving_summary
      return Step.new(note: :hand_to_seller)
    end

    Step.new(reply: buttons(t('choose_payment'), options.map { |option| [option[:key], option[:label]] }))
  end

  # By the key or the label of the button.
  def choose_payment(choice)
    require_step!('payment', 'delivery_method')
    options = payment_options.offered
    option = pick(options, choice) { |item| [item[:key], item[:label]] }
    raise flow_error(:unknown_option, option: choice, options: options.pluck(:label).join(', ')) unless option
    return pay_online(option) if option[:requires_checkout]
    return placed_on_delivery(nil) if payment_options.delivery_methods.empty?

    cart.update!(checkout_step: 'delivery_method')
    Step.new(reply: list(t('choose_delivery_method'), t('delivery_method_button'),
                         payment_options.delivery_methods.map { |method| ["delivery_method:#{method[:key]}", method[:label], nil] }))
  end

  def choose_delivery_method(choice)
    require_step!('delivery_method')
    method = pick(payment_options.delivery_methods, choice) { |item| [item[:key], item[:label]] }
    raise flow_error(:unknown_option, option: choice, options: payment_options.delivery_methods.pluck(:label).join(', ')) unless method

    placed_on_delivery(method)
  end

  private

  def review_step
    summary = Catalog::CartService.new(conversation: conversation, added_by: 'ai').summary_text(header: t('summary_header'))
    Step.new(reply: buttons(summary, [[GO_TO_PAYMENT, t('go_to_payment_button')]]))
  end

  def placed_on_delivery(method)
    order = place_order(payment_method: method&.dig(:key), pay_on_delivery: true)
    content = t(method ? 'placed_on_delivery' : 'placed_on_delivery_any', number: order.number, total: Catalog.format_price(order.total),
                                                                          method: method&.dig(:label), delivery: delivery_text(order))
    Step.new(order: order, note: :order_placed, reply: text([content, t('after_order')].join("\n")))
  end

  def placed_without_payment
    order = place_order(payment_method: nil, pay_on_delivery: false)
    content = t('placed_without_payment', number: order.number, total: Catalog.format_price(order.total), delivery: delivery_text(order))
    Step.new(order: order, note: :placed_without_payment, reply: text(content))
  end

  def pay_online(option)
    order = place_order(payment_method: option[:key], pay_on_delivery: false)
    url = Catalog::CheckoutService.new(order: order, option_key: option[:key], sender: sender).perform(send_message: false)
    content = [t('placed_online', number: order.number, total: Catalog.format_price(order.total), option: option[:label]), url,
               t('after_order')].join("\n")
    Step.new(order: order, note: :order_placed, reply: { 'content' => content, 'content_attributes' => { 'cta_url' => { 'url' => url, 'display_text' => t('pay_button') } } })
  rescue CustomExceptions::Catalog::PaymentError => e
    Rails.logger.warn("[Catalog] Payment link for order #{order.id} failed: #{e.message}")
    Step.new(order: order, note: :payment_link_failed, reply: text(t('placed_without_link', number: order.number)))
  end

  def hand_to_seller
    summary = Catalog::CartService.new(conversation: conversation, added_by: 'ai').summary_text(header: t('seller_note_header'))
    conversation.messages.create!(message_type: :outgoing, private: true, account_id: conversation.account_id,
                                  inbox_id: conversation.inbox_id, sender: sender, content: summary)
  end

  def place_order(payment_method:, pay_on_delivery:)
    expected_step = cart.checkout_step
    cart.with_lock do
      require_step!(expected_step)
      cart.update!(payment_method: payment_method, pay_on_delivery: pay_on_delivery, change_for: nil, checkout_step: nil)
      Catalog::OrderCreationService.new(cart: cart, source: 'ai').perform
    end
  end

  def delivery_text(order)
    return t('pickup') unless order.freight
    return t('delivery_to_arrange') if order.freight['to_arrange']

    t('delivery', name: order.freight['name'], count: order.freight['lead_days'].to_i)
  end

  def freight_detail(option)
    [Catalog.format_price(option['value']), t('lead_days', count: option['lead_days'].to_i)].join(' · ')
  end

  # The option the customer chose, by its key or name (the block gives both). A tapped list row comes back
  # as its title, which WhatsApp cuts to the list limit: a cut title counts only when no other option is
  # cut to the same one.
  def pick(options, choice)
    value = choice.to_s.strip
    exact = options.find do |item|
      key, label = yield(item)
      value.casecmp?(key.to_s) || value.casecmp?(label.to_s) || value == "freight:#{key}" || value == "delivery_method:#{key}"
    end
    return exact if exact

    cut = options.select { |item| value.casecmp?(yield(item).last.to_s.truncate(Starchat::Whatsapp::Providers::CatalogMessages::LIST_TITLE_LIMIT)) }
    cut.first if cut.one?
  end

  def require_step!(*steps)
    raise flow_error(:empty_cart) unless cart
    raise flow_error(:wrong_step, step: cart.checkout_step || 'shopping', expected: steps.join(' or ')) unless steps.include?(cart.checkout_step)
  end

  # Up to 3 reply buttons, as an input_select WhatsApp sends as buttons.
  def buttons(content, choices)
    { 'content' => content, 'content_type' => 'input_select',
      'content_attributes' => { 'items' => choices.map { |value, title| { 'title' => title, 'value' => value } } } }
  end

  def list(content, button, rows)
    { 'content' => content, 'content_attributes' => {
      'catalog_list' => { 'button' => button, 'rows' => rows.map { |id, title, description| { 'id' => id, 'title' => title, 'description' => description }.compact } }
    } }
  end

  def text(content)
    { 'content' => content }
  end

  def payment_options
    @payment_options ||= Catalog::PaymentOptions.new(conversation.account)
  end

  def t(key, **)
    I18n.with_locale(conversation.account.locale) { I18n.t("catalog.flow.#{key}", **) }
  end

  def flow_error(reason, **details)
    CustomExceptions::Catalog::FlowError.new(reason: reason, **details)
  end
end
