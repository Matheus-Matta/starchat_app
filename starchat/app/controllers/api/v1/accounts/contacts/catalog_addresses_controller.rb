class Api::V1::Accounts::Contacts::CatalogAddressesController < Api::V1::Accounts::Contacts::BaseController
  include ::Catalog::FeatureCheck

  before_action :fetch_address, only: [:update, :destroy]

  def index
    @addresses = @contact.catalog_addresses
  end

  def create
    @address = @contact.catalog_addresses.create!(address_params.merge(account: Current.account))
    render :show
  end

  def update
    @address.update!(address_params)
    render :show
  end

  def destroy
    @address.destroy!
    head :ok
  end

  private

  def fetch_address
    @address = @contact.catalog_addresses.find(params[:id])
  end

  def address_params
    params.require(:catalog_address).permit(*Catalog::CustomerAddress::FIELDS, :is_default, :is_billing)
  end
end
