json.api_key_configured Current.account.cosmos_api_key.present?
json.features Llm::Models.model_feature_keys do |feature_key|
  json.key feature_key
  json.internal Llm::Models.internal_feature?(feature_key)
  json.selected_model Current.account.cosmos_models&.[](feature_key)
  json.default_model Llm::FeatureRouter.default_model(feature: feature_key, account: Current.account)
  json.models Llm::Models.feature_config(feature_key)[:models]
end
