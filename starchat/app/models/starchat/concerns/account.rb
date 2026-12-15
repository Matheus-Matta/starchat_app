module Starchat::Concerns::Account
  extend ActiveSupport::Concern

  def cosmos_auto_resolve_mode
    raw = settings['cosmos_auto_resolve_mode'].presence
    return raw if raw

    return 'disabled' if settings['cosmos_disable_auto_resolve'].present?

    feature_enabled?('cosmos_tasks') ? 'evaluated' : 'legacy'
  end

  def cosmos_auto_resolve_mode=(value)
    settings['cosmos_auto_resolve_mode'] = value
  end

  def cosmos_auto_resolve_legacy?    = cosmos_auto_resolve_mode == 'legacy'
  def cosmos_auto_resolve_evaluated? = cosmos_auto_resolve_mode == 'evaluated'
  def cosmos_auto_resolve_disabled?  = cosmos_auto_resolve_mode == 'disabled'

  def cosmos_preferences
    saved_models    = (settings['cosmos_models'] || {}).stringify_keys
    saved_features  = (settings['cosmos_features'] || {}).stringify_keys

    # Route through the FeatureRouter rather than the raw default so the preferences
    # match the model a service would actually pick — it is what applies the Cosmos V2
    # assistant default.
    models = Llm::Models.feature_keys.each_with_object({}) do |feature, h|
      h[feature] = saved_models[feature].presence || Llm::FeatureRouter.resolve(feature: feature, account: self)[:model]
    end

    features = Llm::Models.feature_keys.each_with_object({}) do |feature, h|
      h[feature] = saved_features[feature] == true || saved_features[feature].to_s == 'true' ? true : false
    end

    { models: models, features: features }
  end

  # The customer details a sale needs before the order, in the order they are asked.
  def catalog_required_details
    { document: catalog_require_document != false, email: catalog_require_email == true }.select { |_detail, required| required }.keys
  end

  included do
    store_accessor :settings, :conversation_required_attributes
    store_accessor :settings, :catalog_payment_options
    # Sales options from the Cosmos Sales tab: an agent sending a product also sends its photos;
    store_accessor :settings, :catalog_send_product_photos
    # without online payment, Cosmos still places orders (Catalog::PaymentOptions#offered).
    store_accessor :settings, :catalog_place_order_without_payment
    # What a sale asks the customer before the order: the CPF or CNPJ unless turned off, the email when turned on.
    # The phone needs no asking: the order keeps the contact's, which WhatsApp gives.
    store_accessor :settings, :catalog_require_document, :catalog_require_email
    encrypts :cosmos_api_key if Starchats.encryption_configured?

    before_validation :compact_cosmos_models
    validate :validate_cosmos_models
    validate :validate_cosmos_api_key, if: -> { cosmos_api_key.present? && will_save_change_to_cosmos_api_key? }

    has_many :sla_policies, dependent: :destroy_async
    has_many :applied_slas, dependent: :destroy_async
    has_many :custom_roles, dependent: :destroy_async
    has_many :agent_capacity_policies, dependent: :destroy_async

    has_many :cosmos_assistants, dependent: :destroy_async, class_name: 'Cosmos::Assistant'
    has_many :cosmos_assistant_responses, dependent: :destroy_async, class_name: 'Cosmos::AssistantResponse'
    has_many :cosmos_faq_observations, dependent: :destroy_async, class_name: 'Cosmos::FaqObservation'
    has_many :cosmos_faq_suggestions, dependent: :destroy_async, class_name: 'Cosmos::FaqSuggestion'
    has_many :cosmos_documents, dependent: :destroy_async, class_name: 'Cosmos::Document'
    has_many :cosmos_custom_tools, dependent: :destroy_async, class_name: 'Cosmos::CustomTool'
    has_many :cosmos_agent_sessions, dependent: :destroy_async, class_name: 'Cosmos::AgentSession'
    has_many :conversation_outcomes, dependent: :destroy_async
    has_many :conversation_monitors, class_name: 'ConversationMonitors::Monitor', dependent: :destroy_async
    has_many :monitor_automation_deliveries, class_name: 'ConversationMonitors::AutomationDelivery', dependent: :delete_all

    has_many :copilot_threads, dependent: :destroy_async
    has_many :catalog_categories, dependent: :delete_all, class_name: 'Catalog::Category'
    has_many :catalog_brands, dependent: :delete_all, class_name: 'Catalog::Brand'
    has_many :catalog_products, dependent: :destroy_async, class_name: 'Catalog::Product'
    has_many :catalog_rules, dependent: :destroy_async, class_name: 'Catalog::Rule'
    has_many :catalog_freight_tables, dependent: :destroy_async, class_name: 'Catalog::FreightTable'
    has_many :catalog_coupons, dependent: :destroy_async, class_name: 'Catalog::Coupon'
    has_many :catalog_service_groups, dependent: :delete_all, class_name: 'Catalog::ServiceGroup'
    has_many :catalog_orders, dependent: :destroy_async, class_name: 'Catalog::Order'
    has_many :catalog_customer_profiles, dependent: :delete_all, class_name: 'Catalog::CustomerProfile'
    has_many :catalog_variants, class_name: 'Catalog::Variant', dependent: nil
    has_many :calls, dependent: :destroy_async

    has_one :saml_settings, dependent: :destroy_async, class_name: 'AccountSamlSettings'
  end

  private

  # A blank value means "no override", so drop it instead of persisting an empty string
  # that later reads as a configured-but-invalid model.
  def compact_cosmos_models
    return if cosmos_models.blank?

    self.cosmos_models = cosmos_models.reject { |_feature, model| model.blank? }
  end

  def validate_cosmos_models
    return if cosmos_models.blank?

    (cosmos_models || {}).each do |feature, model|
      next if model.blank?

      # Check the key first: an unknown feature is a different mistake from a bad model,
      # and reporting it as the latter sends people looking at the wrong thing.
      next errors.add(:cosmos_models, "'#{feature}' is not a known feature") unless Llm::Models.feature?(feature)
      next if Llm::Models.valid_model_for?(feature, model)

      errors.add(:cosmos_models, "#{model} is not a valid model for #{feature}")
    end
  end

  def validate_cosmos_api_key
    return if Integrations::Openai::KeyValidator.valid?(cosmos_api_key)

    errors.add(:base, I18n.t('errors.openai.invalid_api_key'))
  end
end
