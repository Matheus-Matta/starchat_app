class Api::V1::Accounts::Conversations::CatalogCartsController < Api::V1::Accounts::Conversations::BaseController
  include ::Catalog::FeatureCheck

  rescue_from CustomExceptions::Catalog::CartError, with: :render_error_response
  before_action :fetch_item, only: [:update_item, :remove_item]

  def show
    render_cart
  end

  def add_item
    variant = Current.account.catalog_variants.find(params.require(:variant_id))
    parent_item = cart_service.cart.items.find(params[:parent_item_id]) if params[:parent_item_id].present?
    cart_service.add_item(variant: variant, quantity: params.fetch(:quantity, 1), parent_item: parent_item)
    render_cart
  end

  def update_item
    cart_service.update_quantity(@item, params.require(:quantity))
    render_cart
  end

  def remove_item
    cart_service.remove_item(@item)
    render_cart
  end

  def send_summary
    @conversation.messages.create!(message_type: :outgoing, account_id: Current.account.id, inbox_id: @conversation.inbox_id,
                                   sender: Current.user, content: cart_service.summary_text,
                                   content_attributes: { catalog_generated: true })
    cart_service.cart.update!(sent_at: Time.current)
    render_cart
  end

  def send_products
    variants = Current.account.catalog_variants.includes(product: :category).find(params.require(:variant_ids))
    whole_catalog = ActiveModel::Type::Boolean.new.cast(params[:whole_catalog])
    # The other photos go first as an album, so the product card with its photo, text and button closes the sequence.
    if Current.account.catalog_send_product_photos && !whole_catalog
      variants.each do |variant|
        Catalog::ProductPhotosService.new(conversation: @conversation, variant: variant, sender: Current.user, except_display_image: true).perform
      end
    end
    Catalog::ProductMessageService.new(conversation: @conversation, variants: variants, sender: Current.user, text: params[:text],
                                       whole_catalog: whole_catalog).perform
    head :ok
  rescue ArgumentError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def choose_freight
    Catalog::CartDeliveryService.new(cart: cart_service.cart).choose(params.require(:table_id))
    render_cart
  end

  def choose_payment
    cart_service.choose_payment(payment_method: params[:payment_method], pay_on_delivery: params[:pay_on_delivery],
                                change_for: params[:change_for])
    render_cart
  end

  def apply_coupon
    cart_service.apply_coupon(params.require(:code))
    render_cart
  end

  def remove_coupon
    cart_service.remove_coupon
    render_cart
  end

  # Quotes again now, for an agent who just changed the address or the freight tables.
  # Without an open cart there is nothing to deliver, and none is opened for it.
  def refresh_freight
    cart = Catalog::Cart.open_for(@conversation)
    Catalog::CartDeliveryService.new(cart: cart).refresh if cart
    render_cart
  end

  def create_order
    cart = Catalog::Cart.open_for(@conversation)
    raise CustomExceptions::Catalog::OrderError.new(reason: :empty_cart) unless cart

    # The customer details the account requires; a delivery already has its address with the freight.
    # Cosmos asks for them in its own flow (Catalog::SalesFlowService).
    missing = cart.missing_customer_detail
    raise CustomExceptions::Catalog::OrderError.new(reason: :"missing_#{missing}") if missing

    @order = Catalog::OrderCreationService.new(cart: cart, source: 'agent', user: Current.user).perform
    @order.message_customer(:created_message, sender: Current.user)
    render 'api/v1/accounts/catalog/orders/show'
  end

  def close
    Catalog::Cart.open_for(@conversation)&.update!(status: 'closed')
    render_cart
  end

  private

  def render_cart
    @cart = Catalog::Cart.open_for(@conversation)
    @suggestions = @cart ? Catalog::CartService.new(conversation: @conversation, added_by: 'agent').suggestions : []
    render :show
  end

  def cart_service
    @cart_service ||= Catalog::CartService.new(conversation: @conversation, added_by: 'agent')
  end

  def fetch_item
    cart = Catalog::Cart.open_for(@conversation) || raise(ActiveRecord::RecordNotFound)
    @item = cart.items.find(params[:item_id])
  end
end
