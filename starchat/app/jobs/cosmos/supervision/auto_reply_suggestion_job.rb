# Drafts a reply for the agent handling a conversation, after the customer wrote. The draft
# reaches the agent's editor through an automatic reply_suggestion Copilot thread.
class Cosmos::Supervision::AutoReplySuggestionJob < ApplicationJob
  queue_as :default

  # A customer often sends a few messages in a row: wait so only the last one gets a draft.
  DEBOUNCE = 5.seconds

  discard_on ActiveJob::DeserializationError

  def perform(message)
    conversation = message.conversation
    assistant = message.inbox.cosmos_assistant
    return unless suggestion_due?(message, conversation, assistant)

    thread = message.account.copilot_threads.create!(
      thread_type: :reply_suggestion, user: conversation.assignee, assistant: assistant, conversation: conversation,
      title: I18n.with_locale(message.account.locale) { I18n.t('cosmos.supervision.reply_suggestion_title') }
    )
    Cosmos::Copilot::ReplySuggestionJob.perform_later(assistant: assistant, conversation_id: conversation.display_id,
                                                      user_id: conversation.assignee_id, copilot_thread_id: thread.id)
  end

  private

  def suggestion_due?(message, conversation, assistant)
    return false unless assistant&.auto_reply_suggestion_enabled?
    return false unless conversation.open? && conversation.assignee.present?
    # Each draft uses a Cosmos response credit.
    return false unless message.inbox.cosmos_active?

    latest_public_message_id(conversation) == message.id
  end

  def latest_public_message_id(conversation)
    conversation.messages.where(message_type: [:incoming, :outgoing], private: false).reorder(created_at: :desc, id: :desc).pick(:id)
  end
end
