class Cosmos::Tools::Copilot::SearchConversationsService < Cosmos::Tools::BaseService
  include Cosmos::Copilot::ConversationAccess

  # Each conversation goes with its whole message history, so a few already fill the model context.
  MAX_CONVERSATIONS = 20

  def name
    'search_conversations'
  end

  def description
    'Search conversations based on parameters'
  end

  def parameters
    {
      type: 'object',
      properties: properties,
      required: []
    }
  end

  def execute(arguments)
    status = arguments['status']
    contact_id = arguments['contact_id']
    priority = arguments['priority']
    labels = arguments['labels']

    conversations = get_conversations(status, contact_id, priority, labels)

    return 'No conversations found' unless conversations.exists?

    total_count = conversations.count
    conversations = conversations.includes(:contact, inbox: :channel).limit(MAX_CONVERSATIONS)

    <<~RESPONSE
      #{total_count > MAX_CONVERSATIONS ? "Found #{total_count} conversations (showing first #{MAX_CONVERSATIONS})" : "Total number of conversations: #{total_count}"}
      #{conversations.map { |conversation| conversation.to_llm_text(include_contact_details: true) }.join("\n---\n")}
    RESPONSE
  end

  def active?
    user_has_permission('conversation_manage') ||
      user_has_permission('conversation_unassigned_manage') ||
      user_has_permission('conversation_participating_manage')
  end

  private

  def get_conversations(status, contact_id, priority, labels)
    conversations = permissible_conversations
    conversations = conversations.where(contact_id: contact_id) if contact_id.present?
    conversations = conversations.where(status: status) if status.present?
    conversations = conversations.where(priority: priority) if priority.present?
    conversations = conversations.tagged_with(labels, any: true) if labels.present?
    conversations
  end

  def permissible_conversations
    accessible_conversations(account: @assistant.account, user: @user)
  end

  def properties
    {
      contact_id: { type: 'number', description: 'Filter conversations by contact ID' },
      status: { type: 'string', enum: %w[open resolved pending snoozed], description: 'Filter conversations by status' },
      priority: { type: 'string', enum: %w[low medium high urgent], description: 'Filter conversations by priority' },
      labels: { type: 'array', items: { type: 'string' }, description: 'Filter conversations by labels' }
    }
  end
end
