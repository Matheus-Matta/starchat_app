# Drafts a reply for the agent handling a conversation, after the customer wrote. The draft
# reaches the agent's editor through an automatic reply_suggestion Copilot thread.
class Cosmos::Supervision::AutoReplySuggestionJob < ApplicationJob
  queue_as :default

  # A customer often sends a few messages in a row: wait so only the last one gets a draft,
  # and none when the agent answers meanwhile.
  DEBOUNCE = 15.seconds

  discard_on ActiveJob::DeserializationError

  def perform(message)
    conversation = message.conversation
    assistant = message.inbox.cosmos_assistant
    return unless suggestion_due?(message, conversation, assistant)

    threads = message.account.copilot_threads.type_reply_suggestion
    # Only the draft for the latest message matters: the earlier finished ones of the conversation go.
    # One still being written is left to its job, which needs it, and goes with the next draft.
    threads.where(user_id: conversation.assignee_id, conversation: conversation)
           .where(id: CopilotMessage.assistant.select(:copilot_thread_id)).destroy_all
    thread = threads.create!(
      user: conversation.assignee, assistant: assistant, conversation: conversation,
      title: I18n.with_locale(message.account.locale) { I18n.t('cosmos.supervision.reply_suggestion_title') }
    )
    Cosmos::Copilot::ReplySuggestionJob.perform_later(assistant: assistant, conversation_id: conversation.display_id,
                                                      user_id: conversation.assignee_id, copilot_thread_id: thread.id)
  end

  private

  def suggestion_due?(message, conversation, assistant)
    return false unless assistant&.auto_reply_suggestion_enabled?
    return false unless conversation.open? && conversation.assignee.present?
    # A draft nobody sees in time is a wasted credit.
    return false unless OnlineStatusTracker.get_presence(message.account_id, 'User', conversation.assignee_id)
    # Each draft uses a Cosmos response credit.
    return false unless message.inbox.cosmos_active?

    latest_public_message_id(conversation) == message.id
  end

  def latest_public_message_id(conversation)
    conversation.messages.where(message_type: [:incoming, :outgoing], private: false).reorder(created_at: :desc, id: :desc).pick(:id)
  end
end
