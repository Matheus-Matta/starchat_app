class Api::V1::Accounts::Conversations::CatalogCartsController < Api::V1::Accounts::Conversations::BaseController
  before_action :ensure_catalog_enabled!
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
                                   sender: Current.user, content: cart_service.summary_text)
    cart_service.cart.update!(sent_at: Time.current)
    render_cart
  end

  def send_products
    variants = Current.account.catalog_variants.includes(product: :category).find(params.require(:variant_ids))
    Catalog::ProductMessageService.new(conversation: @conversation, variants: variants, sender: Current.user, text: params[:text]).perform
    head :ok
  rescue ArgumentError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def close
    cart_service.cart.update!(status: 'closed')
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
    @item = cart_service.cart.items.find(params[:item_id])
  end

  def ensure_catalog_enabled!
    return if Current.account.feature_enabled?('catalog')

    render json: { error: I18n.t('errors.catalog.disabled') }, status: :forbidden
  end
end
