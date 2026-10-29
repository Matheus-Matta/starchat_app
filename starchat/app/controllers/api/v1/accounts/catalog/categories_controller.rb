class Api::V1::Accounts::Catalog::CategoriesController < Api::V1::Accounts::Catalog::BaseController
  before_action :fetch_category, only: [:update, :destroy]

  def index
    @categories = Current.account.catalog_categories.includes(:parent).ordered
    @products_counts = Current.account.catalog_products.group(:category_id).count
  end

  def create
    @category = Current.account.catalog_categories.create!(category_params)
  end

  def update
    @category.update!(category_params)
  end

  def destroy
    return render_destroy_errors(@category) unless @category.destroy

    head :ok
  end

  private

  def fetch_category
    @category = Current.account.catalog_categories.find(params[:id])
  end

  def category_params
    params.require(:category).permit(:name, :parent_id, :description, :position, :active)
  end
end
