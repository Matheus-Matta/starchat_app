module Starchat::Account::ConversationsResolutionSchedulerJob
  def perform
    super

    resolve_cosmos_conversations
  end

  private

  def resolve_cosmos_conversations
    CosmosInbox.all.find_each(batch_size: 100) do |cosmos_inbox|
      inbox = cosmos_inbox.inbox
      assistant = cosmos_inbox.cosmos_assistant

      next if inbox.email? || inbox.external_bot_active?
      next if assistant.blank? || assistant.inactive_conversation_resolution_disabled?

      Cosmos::InboxPendingConversationsResolutionJob.perform_later(
        inbox
      )
    end
  end
end
