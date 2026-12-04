class Cosmos::Tools::Copilot::GetConversationService < Cosmos::Tools::BaseService
  include Cosmos::Copilot::ConversationAccess

  def name
    'get_conversation'
  end

  def description
    'Get details of a conversation including messages and contact information'
  end

  def parameters
    {
      type: 'object',
      properties: {
        conversation_id: {
          type: 'number',
          description: 'The ID of the conversation to retrieve'
        }
      },
      required: %w[conversation_id]
    }
  end

  def execute(arguments)
    conversation_id = arguments['conversation_id']

    Rails.logger.info "#{self.class.name}: Conversation ID: #{conversation_id}"

    return 'Missing required parameters' if conversation_id.blank?

    conversation = accessible_conversation(account: @assistant.account, user: @user, display_id: conversation_id)
    return 'Conversation not found' if conversation.blank?

    # Only the ID: contact details stay behind get_contact and its contact_manage permission.
    "#{conversation.to_llm_text(include_private_messages: true)}\nContact ID: ##{conversation.contact_id}"
  end

  def active?
    user_has_permission('conversation_manage') ||
      user_has_permission('conversation_unassigned_manage') ||
      user_has_permission('conversation_participating_manage')
  end
end
