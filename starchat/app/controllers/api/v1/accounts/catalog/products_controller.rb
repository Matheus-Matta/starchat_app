class Api::V1::Accounts::Catalog::ProductsController < Api::V1::Accounts::Catalog::BaseController
  RESULTS_PER_PAGE = 25
  MAX_BULK_PRODUCTS = 500

  before_action :fetch_product, only: [:show, :update, :destroy, :suggestions, :attach_images, :destroy_image]

  def index
    @products = filtered_products.includes(:category, :brand, :variants, images_attachments: :blob)
                                 .ordered.page(params[:page] || 1).per(RESULTS_PER_PAGE)
  end

  def show; end

  def create
    @product = Current.account.catalog_products.create!(product_params)
    render :show
  end

  def update
    @product.update!(product_params)
    render :show
  end

  def destroy
    return render_destroy_errors(@product) unless @product.destroy

    head :ok
  end

  def suggestions
    @suggestions = Catalog::SuggestionsService.new(product: @product).perform
  end

  def attach_images
    @product.images.attach(params.require(:images))
    render :show
  end

  def destroy_image
    @product.images.find(params[:image_id]).purge_later
    head :ok
  end

  def bulk_upsert
    payloads = params.require(:products)
    return render json: { error: I18n.t('errors.catalog.bulk_limit', limit: MAX_BULK_PRODUCTS) }, status: :unprocessable_entity if payloads.size > MAX_BULK_PRODUCTS

    results = payloads.map.with_index do |payload, index|
      # The upsert service only reads its known keys, so the payload needs no further permit list.
      product = Catalog::ProductUpsertService.new(account: Current.account, attributes: payload.permit!).perform
      { index: index, id: product.id }
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound => e
      { index: index, errors: e.message }
    end

    render json: { results: results }
  end

  private

  def fetch_product
    @product = Current.account.catalog_products.find(params[:id])
  end

  def filtered_products
    products = Current.account.catalog_products
    products = products.services if params[:kind] == 'services'
    products = products.goods if params[:kind] == 'goods'
    products = products.search(params[:q]) if params[:q].present?
    products = products.where(category_id: Catalog::Category.with_descendant_ids([params[:category_id].to_i])) if params[:category_id].present?
    products = products.where(active: ActiveModel::Type::Boolean.new.cast(params[:active])) if params.key?(:active)
    products
  end

  def product_params
    params.require(:product).permit(
      :name, :reference, :product_type, :sale_method, :unit, :description, :track_stock, :active, :category_id, :brand_id,
      metafields: {},
      variants_attributes: [:id, :sku, :name, :price, :promotional_price, :stock_quantity, :active, :is_default, :position, :_destroy, { options: {} }],
      kit_components_attributes: [:id, :variant_id, :quantity, :_destroy]
    )
  end
end
