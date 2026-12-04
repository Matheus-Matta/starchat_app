require 'agents'

class Cosmos::Tools::BasePublicTool < Agents::Tool
  def initialize(assistant)
    @assistant = assistant
    super()
  end

  # Read-only tools still run after the customer wrote again: nothing they do goes stale.
  def self.read_only!
    define_method(:safe_to_run_after_new_customer_message?) { true }
    private :safe_to_run_after_new_customer_message?
  end

  def execute(tool_context, **params)
    return super unless cosmos_v2_enabled?
    return super if safe_to_run_after_new_customer_message?
    return failure_result('Tool skipped because a newer customer message arrived', tool_context.state) if newer_customer_message_arrived?(tool_context.state)

    super
  rescue ArgumentError => e
    # The model left out or made up an argument: it can call again, instead of the reply failing.
    raise unless e.message.match?(/\A(missing|unknown) keywords?:/)

    "Not done: #{e.message}"
  end

  def active?
    # Public tools are always active
    true
  end

  def permissions
    # Override in subclasses to specify required permissions
    # Returns empty array for public tools (no permissions required)
    []
  end

  private

  def account_scoped(model_class)
    model_class.where(account_id: @assistant.account_id)
  end

  def failure_result(message, state)
    state&.dig(:source) == 'playground' ? "ERROR: #{message}" : message
  end

  def find_conversation(state)
    conversation_id = state&.dig(:conversation, :id)
    return nil unless conversation_id

    account_scoped(::Conversation).find_by(id: conversation_id)
  end

  def find_contact(state)
    contact_id = state&.dig(:contact, :id)
    return nil unless contact_id

    account_scoped(::Contact).find_by(id: contact_id)
  end

  def safe_to_run_after_new_customer_message?
    false
  end

  def cosmos_v2_enabled?
    @assistant.account.feature_enabled?('cosmos_integration_v2')
  end

  def newer_customer_message_arrived?(state)
    responding_to_message_id = state&.dig(:responding_to_message_id)
    return false if responding_to_message_id.blank?

    conversation_id = state&.dig(:conversation, :id)

    ::Message.uncached do
      account_scoped(::Message)
        .where(conversation_id: conversation_id)
        .cosmos_response_triggering
        .exists?(['messages.id > ?', responding_to_message_id])
    end
  end

  def log_tool_usage(action, details = {})
    Rails.logger.info do
      "#{self.class.name}: #{action} for assistant #{@assistant&.id} - #{details.inspect}"
    end
  end
end
