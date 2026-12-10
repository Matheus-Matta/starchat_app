class Api::V1::Accounts::Catalog::RulesController < Api::V1::Accounts::Catalog::BaseController
  before_action :fetch_rule, only: [:update, :destroy]

  def index
    @rules = Current.account.catalog_rules.includes(:categories, :products, :suggested_product).ordered
    @rules = @rules.where(kind: params[:kind]) if params[:kind].present?
  end

  def create
    @rule = Current.account.catalog_rules.create!(rule_params)
  end

  def update
    @rule.update!(rule_params)
  end

  def destroy
    @rule.destroy!
    head :ok
  end

  private

  def fetch_rule
    @rule = Current.account.catalog_rules.find(params[:id])
  end

  def rule_params
    params.require(:rule).permit(:kind, :scope, :suggested_product_id, :position, :price_min, :price_max, :price, :active, :automatic,
                                 category_ids: [], product_ids: [])
  end
end
