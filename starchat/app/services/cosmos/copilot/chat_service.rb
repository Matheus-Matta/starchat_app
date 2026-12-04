require 'openai'

class Cosmos::Copilot::ChatService < Llm::BaseOpenAiService
  include Cosmos::ChatHelper
  include Integrations::LlmInstrumentation
  include Cosmos::Copilot::ConversationAccess

  attr_reader :assistant, :account, :user, :copilot_thread, :previous_history, :messages

  LLM_FEATURE = 'copilot'.freeze

  def initialize(assistant, config)
    # Routed through the copilot feature so account-level model overrides apply.
    super(feature: LLM_FEATURE, account: assistant.account, fallback_model: Llm::Models.default_model_for(LLM_FEATURE))

    @assistant = assistant
    @account = assistant.account
    @user = nil
    @copilot_thread = nil
    @previous_history = []
    @conversation = nil
    @conversation_id = nil

    setup_user(config)
    setup_conversation(config)
    setup_message_history(config)
    @tools = build_tools
    @messages = build_messages
  end

  # A thread already holds the user message that triggered this response in its history.
  def generate_response(input)
    @messages << { role: 'user', content: input } if input.present? && @copilot_thread.blank?
    response = request_chat_completion

    Rails.logger.debug { "#{self.class.name} Assistant: #{@assistant.id}, Received response #{response}" }
    Rails.logger.info(
      "#{self.class.name} Assistant: #{@assistant.id}, Incrementing response usage for account #{@account.id}"
    )
    @account.increment_response_usage

    response
  end

  private

  def setup_user(config)
    @user = @account.users.find_by(id: config[:user_id]) if config[:user_id].present?
  end

  def setup_conversation(config)
    return if @user.blank? || config[:conversation_id].blank?

    @conversation = accessible_conversation(account: @account, user: @user, display_id: config[:conversation_id])
    @conversation_id = @conversation&.display_id
  end

  def build_messages
    messages = [system_message]
    messages << account_id_context
    messages += @previous_history if @previous_history.present?
    messages += current_viewing_history
    messages
  end

  def setup_message_history(config)
    Rails.logger.info(
      "#{self.class.name} Assistant: #{@assistant.id}, Previous History: #{config[:previous_history]&.length || 0}, Language: #{config[:language]}"
    )

    @copilot_thread = @account.copilot_threads.find_by(id: config[:copilot_thread_id]) if config[:copilot_thread_id].present?
    @previous_history = if @copilot_thread.present?
                          @copilot_thread.previous_history
                        else
                          config[:previous_history].presence || []
                        end
  end

  def build_tools
    [
      Cosmos::Tools::SearchDocumentationService,
      Cosmos::Tools::Copilot::GetArticleService,
      Cosmos::Tools::Copilot::GetContactService,
      Cosmos::Tools::Copilot::GetConversationService,
      Cosmos::Tools::Copilot::SearchArticlesService,
      Cosmos::Tools::Copilot::SearchContactsService,
      Cosmos::Tools::Copilot::SearchConversationsService,
      Cosmos::Tools::Copilot::SearchLinearIssuesService
    ].map { |klass| klass.new(@assistant, user: @user) }.select(&:active?)
  end

  def system_message
    {
      role: 'system',
      content: Cosmos::Llm::SystemPromptsService.copilot_response_generator(
        @assistant.config['product_name'],
        tools_summary,
        @assistant.config
      )
    }
  end

  def tools_summary
    @tools.map { |tool| "- #{tool.class.name}: #{tool.description}" }.join("\n")
  end

  def account_id_context
    {
      role: 'system',
      content: "The current account id is #{@account.id}. The account is using #{@account.locale_english_name} as the language."
    }
  end

  def current_viewing_history
    return [] if @conversation.blank?

    Rails.logger.info("#{self.class.name} Assistant: #{@assistant.id}, Setting viewing history for conversation_id=#{@conversation_id}")
    [{
      role: 'system',
      content: <<~HISTORY.strip
        You are currently viewing the conversation with the following details:
        Conversation ID: #{@conversation_id}
        Contact ID: #{@conversation.contact_id}
      HISTORY
    }]
  end

  def persist_message(message, message_type = 'assistant')
    return if @copilot_thread.blank?

    @copilot_thread.copilot_messages.create!(
      message: message,
      message_type: message_type
    )
  end

  def feature_name
    'copilot'
  end
end
