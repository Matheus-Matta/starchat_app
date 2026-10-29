class Api::V1::Accounts::Cosmos::PreferencesController < Api::V1::Accounts::BaseController
  before_action -> { authorize(Current.account, :update?) }

  def show; end

  def update
    Current.account.cosmos_api_key = params[:api_key].presence if params.key?(:api_key)
    Current.account.cosmos_models = params.require(:cosmos_models).permit(*Llm::Models.model_feature_keys).to_h if params.key?(:cosmos_models)
    Current.account.save!
    render :show
  end
end
