json.api_key_configured Current.account.cosmos_api_key.present?
json.catalog_send_product_photos Current.account.catalog_send_product_photos.present?
json.catalog_place_order_without_payment Current.account.catalog_place_order_without_payment.present?
json.catalog_require_document Current.account.catalog_required_details.include?(:document)
json.catalog_require_email Current.account.catalog_required_details.include?(:email)
json.features Llm::Models.feature_keys do |feature_key|
  json.key feature_key
  json.selected_model Current.account.cosmos_models&.[](feature_key)
  json.default_model Llm::FeatureRouter.default_model(feature: feature_key, account: Current.account)
  json.models Llm::Models.feature_config(feature_key)[:models]
end
