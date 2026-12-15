class Api::V1::Accounts::Cosmos::PreferencesController < Api::V1::Accounts::BaseController
  before_action -> { authorize(Current.account, :update?) }

  def show; end

  def update
    Current.account.cosmos_api_key = params[:api_key].presence if params.key?(:api_key)
    Current.account.cosmos_models = cosmos_models if params.key?(:cosmos_models)
    %i[catalog_send_product_photos catalog_place_order_without_payment catalog_require_document catalog_require_email].each do |key|
      Current.account.public_send("#{key}=", ActiveModel::Type::Boolean.new.cast(params[key])) if params.key?(key)
    end
    Current.account.save!
    render :show
  end

  private

  # Account admins manage only the public features; internal overrides stay with Super Admin.
  def cosmos_models
    internal_overrides = (Current.account.cosmos_models || {}).slice(*Llm::Models.internal_feature_keys)
    internal_overrides.merge(params.permit(cosmos_models: Llm::Models.feature_keys)[:cosmos_models].to_h)
  end
end
