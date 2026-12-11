# Orders closed from conversations. Agents sell, so they move orders too; they see the
# orders of the conversations they can open and the ones they created.
class Api::V1::Accounts::Catalog::OrdersController < Api::V1::Accounts::Catalog::BaseController
  RESULTS_PER_PAGE = 25

  skip_before_action :check_admin_authorization?
  before_action :fetch_order, except: [:index]
  rescue_from CustomExceptions::Catalog::CartError, with: :render_error_response

  def index
    orders = visible_orders
    orders = orders.where(contact_id: params[:contact_id]) if params[:contact_id].present?
    orders = search(orders) if params[:q].present?
    @status_counts = orders.group(:overall_status).count
    orders = orders.where(overall_status: params[:status]) if params[:status].present?
    @orders = orders.includes(:seller, :conversation, :shipments,
                              { items: { variant: [{ image_attachment: :blob }, { product: { images_attachments: :blob } }] } },
                              { payments: [:created_by, { receipt_attachment: :blob }] }, attachments_attachments: :blob)
                    .newest_first.page(params[:page] || 1).per(RESULTS_PER_PAGE)
  end

  def show; end

  def update
    order_service.update_details(params.slice(:discount, :notes).permit(:discount, :notes).to_h.symbolize_keys)
    render :show
  end

  def confirm
    order_service.confirm
    render :show
  end

  def fulfillment
    order_service.advance(params.require(:step))
    render :show
  end

  def add_payment
    order_service.add_payment(payment_method: params.require(:payment_method), amount: params.require(:amount),
                              tendered_amount: params[:tendered_amount], reference: params[:reference], receipt: params[:receipt])
    @order.message_customer(:paid_message, sender: Current.user) if @order.payment_status == 'paid'
    render :show
  end

  def remove_payment
    order_service.remove_payment(@order.payments.find(params[:payment_id]))
    render :show
  end

  def add_attachment
    order_service.add_attachment(params.require(:attachment))
    render :show
  end

  def remove_attachment
    order_service.remove_attachment(@order.attachments.find(params[:attachment_id]))
    render :show
  end

  # Sends the customer the Mercado Pago link to pay what is left, with Pix or credit card.
  def payment_link
    Catalog::CheckoutService.new(order: @order, option_key: params.require(:option), sender: Current.user).perform
    render :show
  end

  def cancel
    order_service.cancel(params[:reason])
    render :show
  end

  def add_shipment
    order_service.add_shipment(shipment_params)
    render :show
  end

  def update_shipment
    order_service.update_shipment(@order.shipments.find(params[:shipment_id]), shipment_params)
    render :show
  end

  def remove_shipment
    @order.shipments.find(params[:shipment_id]).destroy!
    render :show
  end

  # Sends the customer the carrier, code and link of the package in the order's conversation.
  def notify_shipment
    @order.message_tracking(@order.shipments.find(params[:shipment_id]), sender: Current.user)
    render :show
  end

  private

  def shipment_params
    params.require(:shipment).permit(:status, :carrier, :tracking_code, :tracking_url, :shipped_at, :delivered_at, :notes)
  end

  def visible_orders
    orders = Current.account.catalog_orders
    return orders if Current.account_user.administrator?

    conversations = Conversations::PermissionFilterService.new(Current.account.conversations, Current.user, Current.account).perform
    orders.where(conversation_id: conversations.select(:id)).or(orders.where(created_by: Current.user))
  end

  # By number, CPF/CNPJ or customer name.
  def search(orders)
    query = params[:q].to_s.strip
    matches = orders.where('catalog_orders.customer_name ILIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(query)}%")
    digits = query.gsub(/\D/, '')
    return matches if digits.empty?

    matches.or(orders.where(number: digits.to_i)).or(orders.where(customer_document: digits))
  end

  def fetch_order
    @order = visible_orders.find(params[:id])
  end

  def order_service
    Catalog::OrderService.new(order: @order, user: Current.user)
  end
end
