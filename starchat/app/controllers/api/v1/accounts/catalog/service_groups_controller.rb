class Api::V1::Accounts::Catalog::ServiceGroupsController < Api::V1::Accounts::Catalog::BaseController
  before_action :fetch_service_group, only: [:update, :destroy]

  def index
    @service_groups = Current.account.catalog_service_groups.ordered
  end

  def create
    @service_group = Current.account.catalog_service_groups.create!(service_group_params)
  end

  def update
    @service_group.update!(service_group_params)
  end

  def destroy
    @service_group.destroy!
    head :ok
  end

  private

  def fetch_service_group
    @service_group = Current.account.catalog_service_groups.find(params[:id])
  end

  def service_group_params
    params.require(:service_group).permit(:name, :position)
  end
end
