# == Schema Information
#
# Table name: cosmos_assistants
#
#  id                  :bigint           not null, primary key
#  config              :jsonb            not null
#  description         :text
#  guardrails          :jsonb
#  name                :string           not null
#  response_guidelines :jsonb
#  supervision_rules   :jsonb            not null
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  account_id          :bigint           not null
#
# Indexes
#
#  index_cosmos_assistants_on_account_id  (account_id)
#
class Cosmos::Assistant < ApplicationRecord
  DESCRIPTION_LENGTH_LIMIT = 500
  CITATION_SOURCES_STATE_KEY = :cosmos_v2_citation_sources
  AUTO_RESOLVE_MODES = %w[disabled legacy evaluated].freeze
  DEFAULT_INACTIVITY_THRESHOLD_MINUTES = 60
  MINIMUM_INACTIVITY_THRESHOLD_MINUTES = 5
  MAXIMUM_INACTIVITY_THRESHOLD_MINUTES = 1.day.in_minutes.to_i
  INACTIVITY_THRESHOLD_STEP_MINUTES = 5
  # Follow-ups when the customer stops answering: at most three a conversation, and never past the
  # 24-hour window in which WhatsApp lets the store write.
  DEFAULT_FOLLOW_UP_AFTER_MINUTES = 30
  MINIMUM_FOLLOW_UP_AFTER_MINUTES = 5
  MAXIMUM_FOLLOW_UP_AFTER_MINUTES = 23 * 60
  MAXIMUM_FOLLOW_UPS = 3
  RESPONSE_WINDOWS = %w[always business_hours outside_business_hours never].freeze

  include Avatarable
  include Concerns::CosmosToolsHelpers
  include Concerns::Agentable

  self.table_name = 'cosmos_assistants'

  belongs_to :account
  has_many :documents, class_name: 'Cosmos::Document', dependent: :destroy_async
  has_many :responses, class_name: 'Cosmos::AssistantResponse', dependent: :destroy_async
  has_many :faq_suggestions, class_name: 'Cosmos::FaqSuggestion', dependent: :destroy_async
  has_many :cosmos_inboxes,
           class_name: 'CosmosInbox',
           foreign_key: :cosmos_assistant_id,
           dependent: :destroy_async
  has_many :inboxes,
           through: :cosmos_inboxes
  has_many :messages, as: :sender, dependent: :nullify
  has_many :copilot_threads, dependent: :destroy_async
  has_many :scenarios, class_name: 'Cosmos::Scenario', dependent: :destroy_async
  has_many :agent_sessions, class_name: 'Cosmos::AgentSession', dependent: :destroy_async
  has_many :conversation_outcomes, dependent: :destroy_async
  has_many :assigned_conversations, as: :ai_assignee, class_name: '::Conversation', foreign_key: :assignee_agent_bot_id,
                                    dependent: :nullify, inverse_of: :ai_assignee

  store_accessor :config, :temperature, :feature_faq, :feature_memory, :feature_contact_attributes, :product_name,
                 :auto_resolve_mode, :auto_resolve_after, :send_inactivity_resolution_message, :response_window,
                 :feature_catalog_sales, :feature_supervision, :feature_auto_reply_suggestion,
                 :supervision_popup, :supervision_bell, :supervision_better_reply,
                 :follow_up_enabled, :follow_up_after, :follow_up_limit

  before_validation :set_default_auto_resolve_mode, on: :create
  before_validation :normalize_auto_resolve_after
  # The column is required: a cleared list is stored empty.
  before_validation { self.supervision_rules ||= [] }

  validates :name, presence: true
  validates :description, presence: true, length: { maximum: DESCRIPTION_LENGTH_LIMIT }
  validates :account_id, presence: true
  validates_with Cosmos::AudienceValidator
  validate :validate_response_window
  validates :auto_resolve_mode, inclusion: { in: AUTO_RESOLVE_MODES }
  validates :send_inactivity_resolution_message, inclusion: { in: [true, false] }
  validates :follow_up_enabled, inclusion: { in: [true, false] }, allow_nil: true
  validates :follow_up_after, numericality: { only_integer: true, greater_than_or_equal_to: MINIMUM_FOLLOW_UP_AFTER_MINUTES,
                                              less_than_or_equal_to: MAXIMUM_FOLLOW_UP_AFTER_MINUTES }, allow_nil: true
  validates :follow_up_limit, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: MAXIMUM_FOLLOW_UPS },
                              allow_nil: true
  validates :auto_resolve_after,
            numericality: {
              only_integer: true,
              greater_than_or_equal_to: MINIMUM_INACTIVITY_THRESHOLD_MINUTES,
              less_than_or_equal_to: MAXIMUM_INACTIVITY_THRESHOLD_MINUTES
            },
            allow_nil: true

  scope :ordered, -> { order(created_at: :desc) }

  scope :for_account, ->(account_id) { where(account_id: account_id) }

  def available_name
    name
  end

  # The agent's name, and so the `handoff_to_` tool scenarios use to hand the conversation back.
  def agent_name
    name.parameterize(separator: '_')
  end

  def engages?(contact, conversation)
    responds_to_audience?(contact, conversation) && available_now?(conversation)
  end

  def responds_to_audience?(contact, conversation)
    return true if config['audience'].blank?

    Cosmos::AudienceMatcher.new(config['audience']).matches?(contact, conversation)
  end

  def available_now?(conversation)
    response_window = config['response_window']
    return true if response_window.blank? || response_window == 'always'
    return false if supervision_only?

    inbox = conversation.inbox
    return true unless inbox.working_hours_enabled?

    response_window == 'business_hours' ? !inbox.out_of_office? : inbox.out_of_office?
  end

  # Supervision only: Cosmos takes no conversation, which open for the agents as usual, while
  # supervision and reply suggestions keep working.
  def supervision_only?
    config['response_window'] == 'never'
  end

  def auto_resolve_mode
    config.fetch('auto_resolve_mode') { account&.cosmos_auto_resolve_mode || 'evaluated' }
  end

  def inactive_conversation_resolution_disabled?
    auto_resolve_mode == 'disabled'
  end

  def evaluate_inactive_conversations_before_resolving?
    auto_resolve_mode == 'evaluated'
  end

  def inactivity_threshold_minutes
    return DEFAULT_INACTIVITY_THRESHOLD_MINUTES unless account.feature_enabled?('cosmos_integration_v2')

    (config['auto_resolve_after'] || DEFAULT_INACTIVITY_THRESHOLD_MINUTES).to_i
  end

  def send_inactivity_resolution_message
    return true unless account.feature_enabled?('cosmos_integration_v2')

    config.fetch('send_inactivity_resolution_message', true)
  end

  def follow_up_enabled? = follow_up_enabled == true

  def follow_up_after_minutes = (follow_up_after || DEFAULT_FOLLOW_UP_AFTER_MINUTES).to_i

  def follow_up_limit_count = (follow_up_limit || MAXIMUM_FOLLOW_UPS).to_i

  def send_inactivity_resolution_message?
    send_inactivity_resolution_message
  end

  def available_agent_tools
    tools = self.class.built_in_agent_tools.dup

    custom_tools = account.cosmos_custom_tools.enabled.map(&:to_tool_metadata)
    tools.concat(custom_tools)

    tools
  end

  def available_tool_ids = available_agent_tools.pluck(:id)

  def known_tool_ids
    self.class.built_in_tool_ids + account.cosmos_custom_tools.pluck(:slug)
  end

  # Reviews human agents' messages against the supervision rules and warns the admins.
  def supervision_enabled?
    ActiveModel::Type::Boolean.new.cast(feature_supervision).present? && supervision_rules.present?
  end

  # How a supervision alert reaches the admins, each switched on its own; on until turned off.
  # popup: shown at once on their screen. bell: a notification. better_reply: how the message could be written.
  SUPERVISION_OPTIONS = %w[supervision_popup supervision_bell supervision_better_reply].freeze

  def supervision_option?(option)
    raise ArgumentError, "Unknown supervision option: #{option}" unless SUPERVISION_OPTIONS.include?(option.to_s)

    ActiveModel::Type::Boolean.new.cast(config.fetch(option.to_s, true)).present?
  end

  # Drafts a reply for the assignee when the customer writes in a conversation a human handles.
  def auto_reply_suggestion_enabled?
    ActiveModel::Type::Boolean.new.cast(feature_auto_reply_suggestion).present?
  end

  def push_event_data
    assistant_event_data
  end

  def webhook_data
    assistant_event_data
  end

  def customer_visible_citation_urls(citation_document_ids)
    citation_documents = documents.where(id: citation_document_ids.values).index_by(&:id)
    citation_urls = citation_document_ids.transform_values do |document_id|
      citation_documents[document_id.to_i]&.customer_visible_source_url
    end
    citation_urls.compact.transform_keys(&:to_i)
  end

  def citations_enabled?
    config['feature_citation']
  end

  def trusted_citation_urls(run_result)
    return {} unless citations_enabled?

    citation_document_ids = run_result&.context&.dig(:state, CITATION_SOURCES_STATE_KEY) || {}
    customer_visible_citation_urls(citation_document_ids)
  end

  private

  def assistant_event_data
    {
      id: id,
      name: name,
      avatar_url: avatar_url.presence || default_avatar_url,
      description: description,
      created_at: created_at,
      type: 'cosmos_assistant'
    }
  end

  def normalize_auto_resolve_after
    threshold = Integer(auto_resolve_after.to_s, exception: false)
    return unless threshold&.between?(MINIMUM_INACTIVITY_THRESHOLD_MINUTES, MAXIMUM_INACTIVITY_THRESHOLD_MINUTES)

    # Keep API values aligned with the five minute options available in the settings UI.
    self.auto_resolve_after = (threshold.fdiv(INACTIVITY_THRESHOLD_STEP_MINUTES).round * INACTIVITY_THRESHOLD_STEP_MINUTES)
  end

  def validate_response_window
    response_window = config['response_window']
    return if response_window.blank?

    errors.add(:config, 'invalid response_window') unless RESPONSE_WINDOWS.include?(response_window)
  end

  def set_default_auto_resolve_mode
    return if config.key?('auto_resolve_mode')

    self.auto_resolve_mode = account&.cosmos_auto_resolve_mode || 'evaluated'
  end

  def agent_tools
    [
      self.class.resolve_tool_class('faq_lookup').new(self),
      self.class.resolve_tool_class('handoff').new(self),
      *(catalog_sales_enabled? ? catalog_sales_tool_classes.map { |tool_class| tool_class.new(self) } : []),
      *account.cosmos_custom_tools.enabled.map { |custom_tool| custom_tool.tool(self) }
    ]
  end

  def catalog_sales_tool_classes
    [Cosmos::Tools::SearchProductsTool, Cosmos::Tools::GetProductTool, Cosmos::Tools::CatalogOverviewTool, Cosmos::Tools::AddToCartTool,
     Cosmos::Tools::RemoveFromCartTool, Cosmos::Tools::ViewCartTool, Cosmos::Tools::SendProductsTool, Cosmos::Tools::SendProductPhotosTool,
     Cosmos::Tools::QuoteFreightTool, Cosmos::Tools::StartCheckoutTool, Cosmos::Tools::SaveCustomerDocumentTool,
     Cosmos::Tools::SaveCustomerEmailTool, Cosmos::Tools::LookupZipTool,
     Cosmos::Tools::SaveCustomerAddressTool, Cosmos::Tools::ConfirmAddressTool, Cosmos::Tools::ChooseFreightTool,
     Cosmos::Tools::GoToPaymentTool, Cosmos::Tools::ChoosePaymentTool, Cosmos::Tools::ChooseDeliveryMethodTool,
     Cosmos::Tools::ViewOrdersTool]
  end

  # Selling from the catalog is a per-assistant choice on top of the account catalog module.
  # Only the v2 agent has the catalog tools.
  def catalog_sales_enabled?
    account.feature_enabled?('catalog') && account.feature_enabled?('cosmos_integration_v2') &&
      ActiveModel::Type::Boolean.new.cast(feature_catalog_sales).present?
  end

  def prompt_context
    {
      name: name,
      description: description,
      product_name: config['product_name'] || 'this product',
      citation_enabled: citations_enabled?,
      scenarios: scenarios.enabled.map do |scenario|
        {
          title: scenario.title,
          key: scenario.handoff_key,
          description: scenario.description
        }
      end,
      response_guidelines: response_guidelines || [],
      guardrails: guardrails || [],
      # The team reads the handoff reason in the conversation, in the account language.
      account_language: account.locale_english_name,
      catalog_sales_enabled: catalog_sales_enabled?,
      # The Cosmos setting "Send product photos": every product Cosmos talks about goes with a photo.
      catalog_send_product_photos: account.catalog_send_product_photos == true,
      # What a tap on a product card's Add button sends, in the account language, so the model knows it is already in the cart.
      catalog_add_tap: I18n.with_locale(account.locale) { I18n.t('catalog.whatsapp.added_from_button', name: '<product>') },
      # The buttons after an addition, in the account language like the step buttons, so they never go out in English.
      catalog_finish_order: I18n.with_locale(account.locale) { I18n.t('catalog.whatsapp.finish_order_button') },
      catalog_keep_shopping: I18n.with_locale(account.locale) { I18n.t('catalog.whatsapp.keep_shopping_button') }
    }
  end

  def default_avatar_url
    "#{ENV.fetch('FRONTEND_URL', nil)}/brand-assets/logo.png"
  end
end
