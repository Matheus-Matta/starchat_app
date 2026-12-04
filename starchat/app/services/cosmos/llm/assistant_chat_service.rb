class Cosmos::Llm::AssistantChatService < Llm::BaseOpenAiService
  include Cosmos::ChatHelper

  def initialize(assistant:, conversation: nil, source: nil)
    super(feature: 'assistant', account: assistant.account)

    @assistant = assistant
    @conversation = conversation
    @conversation_id = conversation&.display_id
    @source = source
    @messages = [system_message]
    @tools = [Cosmos::Tools::SearchDocumentationService.new(@assistant, user: nil)]
  end

  # additional_message: A single message (String) from the user that should be appended to the chat.
  #                    It can be an empty String or nil when you only want to supply historical messages.
  # message_history:   An Array of already formatted messages that provide the previous context.
  # role:              The role for the additional_message (defaults to `user`).
  #
  # NOTE: Parameters are provided as keyword arguments to improve clarity and avoid relying on
  # positional ordering.
  def generate_response(additional_message: nil, message_history: [], role: 'user')
    @messages += message_history
    @messages << { role: role, content: additional_message } if additional_message.present?
    @messages.insert(-2, { role: 'user', content: Cosmos::CurrentTime.note(@assistant.config['timezone']) }) if @messages.size > 1
    request_chat_completion
  end

  private

  def system_message
    {
      role: 'system',
      content: Cosmos::Llm::SystemPromptsService.assistant_response_generator(@assistant.name, @assistant.config['product_name'], @assistant.config)
    }
  end

  def persist_message(message, message_type = 'assistant')
    # No need to implement
  end

  def feature_name
    'assistant'
  end
end
