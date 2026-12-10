class Api::V1::Accounts::Catalog::CouponsController < Api::V1::Accounts::Catalog::BaseController
  before_action :fetch_coupon, only: [:update, :destroy]

  # Agents see the coupons they can offer while selling.
  def index
    @coupons = Current.account.catalog_coupons.includes({ coupon_products: :product }, :coupon_categories).ordered
    @uses = Current.account.catalog_orders.where(coupon_id: @coupons.map(&:id)).where.not(status: 'cancelled').group(:coupon_id).count
  end

  def create
    @coupon = Current.account.catalog_coupons.create!(coupon_params)
  end

  def update
    @coupon.update!(coupon_params)
  end

  def destroy
    @coupon.destroy!
    head :ok
  end

  private

  def fetch_coupon
    @coupon = Current.account.catalog_coupons.find(params[:id])
  end

  def coupon_params
    params.require(:coupon).permit(
      :code, :name, :description, :discount_type, :value, :active, :starts_at, :ends_at, :start_time, :end_time,
      :usage_limit, :usage_limit_per_customer, :min_subtotal, :max_subtotal, :min_quantity, :max_quantity,
      :min_item_price, :max_item_price, :product_scope, :first_order_only, :exclude_promotional,
      weekdays: [], product_ids: [], excluded_product_ids: [], category_ids: [], excluded_category_ids: []
    )
  end
end
