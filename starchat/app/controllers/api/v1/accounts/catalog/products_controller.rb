class Api::V1::Accounts::Catalog::ProductsController < Api::V1::Accounts::Catalog::BaseController
  RESULTS_PER_PAGE = 25
  MAX_BULK_PRODUCTS = 500

  before_action :fetch_product, only: [:show, :update, :destroy, :suggestions, :attach_images, :destroy_image, :attach_variant_image,
                                       :destroy_variant_image]
  before_action :validate_image_links, only: [:create, :update]

  def index
    products = if params[:q].present?
                 Catalog::ProductSearchService.new(account: Current.account, query: params[:q], products: filtered_products).perform
               else
                 filtered_products.ordered
               end
    @products = products.includes(:category, :brand, :service_group, :payment_discounts, { variants: { image_attachment: :blob } }, { kit_components: :variant },
                                  images_attachments: :blob)
                        .page(params[:page] || 1).per(RESULTS_PER_PAGE)
  end

  def show; end

  def create
    @product = Current.account.catalog_products.create!(product_params)
    import_images
    render :show
  end

  def update
    @product.update!(product_params)
    import_images
    render :show
  end

  def destroy
    return render_record_errors(@product) unless @product.destroy

    head :ok
  end

  def suggestions
    @suggestions = Catalog::SuggestionsService.new(product: @product).perform
  end

  def attach_images
    return render_record_errors(@product) unless @product.images.attach(params.require(:images))

    render :show
  end

  def destroy_image
    @product.images.find(params[:image_id]).purge_later
    head :ok
  end

  def attach_variant_image
    variant = @product.variants.find(params[:variant_id])
    return render_record_errors(variant) unless variant.image.attach(params.require(:image))

    render :show
  end

  def destroy_variant_image
    @product.variants.find(params[:variant_id]).image.purge_later
    head :ok
  end

  def bulk_upsert
    payloads = params.require(:products)
    if payloads.size > MAX_BULK_PRODUCTS
      return render json: { error: I18n.t('errors.catalog.bulk_limit', limit: MAX_BULK_PRODUCTS) }, status: :unprocessable_entity
    end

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
    products = products.where(category_id: Catalog::Category.with_descendant_ids([params[:category_id].to_i])) if params[:category_id].present?
    products = products.where(active: ActiveModel::Type::Boolean.new.cast(params[:active])) if params.key?(:active)
    products
  end

  # Photos given by link: image_urls for the product, image_source_url for a variant (by id or SKU).
  def image_params
    @image_params ||= params.require(:product).permit(image_urls: [], variants_attributes: [:id, :sku, :image_source_url])
  end

  def validate_image_links
    links = [*image_params[:image_urls], *image_params[:variants_attributes].to_a.pluck(:image_source_url)].compact_blank
    return if links.all? { |link| link.match?(%r{\Ahttps?://\S+\z}i) }

    render json: { message: I18n.t('errors.catalog.image_url_invalid') }, status: :unprocessable_entity
  end

  # The photos are downloaded in the background; the product shows them once they arrive.
  def import_images
    Catalog::ImageImportJob.perform_later(@product, image_params[:image_urls]) if image_params[:image_urls].present?
    image_params[:variants_attributes].to_a.each do |attributes|
      next if attributes[:image_source_url].blank?

      variant = @product.variants.find_by!(attributes[:id].present? ? { id: attributes[:id] } : { sku: attributes[:sku].to_s.strip })
      Catalog::ImageImportJob.perform_later(variant, [attributes[:image_source_url]])
    end
  end

  def product_params
    params.require(:product).permit(
      :name, :reference, :product_type, :sale_method, :unit, :description, :track_stock, :active, :category_id, :brand_id, :service_group_id,
      metafields: {},
      variants_attributes: [:id, :sku, :name, :price, :promotional_price, :stock_quantity, :active, :is_default, :position, :_destroy,
                            *Catalog::Variant::COMMERCE_ATTRIBUTES, { options: {} }],
      kit_components_attributes: [:id, :variant_id, :quantity, :_destroy],
      payment_discounts_attributes: [:id, :kind, :value, :_destroy, { payment_methods: [] }]
    )
  end
end
