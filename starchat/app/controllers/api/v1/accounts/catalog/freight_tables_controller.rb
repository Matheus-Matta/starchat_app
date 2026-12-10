class Api::V1::Accounts::Catalog::FreightTablesController < Api::V1::Accounts::Catalog::BaseController
  before_action :fetch_freight_table, only: [:update, :destroy]

  def index
    @freight_tables = Current.account.catalog_freight_tables.includes(:zip_ranges).ordered
  end

  def create
    @freight_table = Current.account.catalog_freight_tables.create!(freight_table_params)
  end

  def update
    @freight_table.update!(freight_table_params)
  end

  def destroy
    @freight_table.destroy!
    head :ok
  end

  # Agents quote the delivery while selling, so this is open to them too.
  def quote
    @quotes = Catalog::FreightQuoteService.new(account: Current.account, zip_code: params.require(:zip_code)).perform
  rescue Catalog::FreightQuoteService::Unavailable => e
    render json: { message: e.message }, status: :unprocessable_entity
  end

  private

  def fetch_freight_table
    @freight_table = Current.account.catalog_freight_tables.find(params[:id])
  end

  def freight_table_params
    params.require(:freight_table).permit(
      :name, :kind, :lead_days, :origin_zip, :price_per_km, :fixed_fee, :min_value, :max_distance_km, :reserve_value, :position, :active,
      zip_ranges_attributes: [:id, :zip_start, :zip_end, :value, :lead_days, :label, :_destroy]
    )
  end
end
