class Api::V1::Accounts::Catalog::BrandsController < Api::V1::Accounts::Catalog::BaseController
  before_action :fetch_brand, only: [:update, :destroy]

  def index
    @brands = Current.account.catalog_brands.ordered
  end

  def create
    @brand = Current.account.catalog_brands.create!(brand_params)
  end

  def update
    @brand.update!(brand_params)
  end

  def destroy
    @brand.destroy!
    head :ok
  end

  private

  def fetch_brand
    @brand = Current.account.catalog_brands.find(params[:id])
  end

  def brand_params
    params.require(:brand).permit(:name, :active)
  end
end
