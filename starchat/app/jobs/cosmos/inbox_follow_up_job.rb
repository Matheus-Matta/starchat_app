# Follows up on the conversations of an inbox where Cosmos spoke last and the customer went quiet: after the
# assistant's waiting time, Cosmos asks whether they are still interested, up to the assistant's limit (three at most)
# in a conversation. A follow-up also restarts the inactivity time before Cosmos resolves the conversation.
class Cosmos::InboxFollowUpJob < MutexApplicationJob
  LOCK_KEY = 'COSMOS_INBOX_FOLLOW_UP::%<inbox_id>d'.freeze
  LOCK_TIMEOUT = 30.minutes
  # Each follow-up makes one LLM call; the scheduler runs every five minutes and picks up the rest.
  FOLLOW_UPS_PER_RUN = 25
  # A conversation quiet for longer is past the WhatsApp window and the longest waiting time.
  QUIET_WINDOW = 24.hours
  COUNT_ATTRIBUTE = 'cosmos_follow_ups'.freeze
  queue_as :cosmos

  # A run for this inbox is still going; the next scheduled run picks up whatever it leaves.
  discard_on LockAcquisitionError

  def perform(inbox)
    @assistant = inbox.cosmos_assistant
    return unless @assistant&.follow_up_enabled?

    with_lock(format(LOCK_KEY, inbox_id: inbox.id), LOCK_TIMEOUT) do
      sent = 0
      quiet_conversations(inbox).find_each do |conversation|
        sent += 1 if follow_up(conversation)
        break if sent >= FOLLOW_UPS_PER_RUN
      end
    end
  end

  private

  def quiet_conversations(inbox)
    inbox.conversations.pending.where(last_activity_at: QUIET_WINDOW.ago...@assistant.follow_up_after_minutes.minutes.ago)
  end

  def follow_up(conversation)
    last_message = awaited_message(conversation)
    return false unless last_message

    attempt = follow_up_count(conversation) + 1
    content = Cosmos::FollowUpMessageService.new(account: conversation.account, conversation: conversation,
                                                 attempt: attempt, limit: @assistant.follow_up_limit_count).perform
    # The LLM call failed: the next run tries again.
    return false if content.blank?

    conversation.with_lock do
      # The customer answered, or someone else wrote, while the message was being written.
      next false unless conversation.reload.pending? && awaited_message(conversation) == last_message

      conversation.messages.create!(message_type: :outgoing, account_id: conversation.account_id, inbox_id: conversation.inbox_id,
                                    sender: @assistant, content: content)
      conversation.update!(additional_attributes: conversation.additional_attributes.to_h.merge(COUNT_ATTRIBUTE => attempt))
      true
    end
  rescue StandardError => e
    StarchatsExceptionTracker.new(e, account: conversation.account).capture_exception
    false
  end

  # The Cosmos message the customer has not answered, when the conversation still has follow-ups left and
  # the channel still lets the store write (the WhatsApp 24-hour window).
  def awaited_message(conversation)
    return if follow_up_count(conversation) >= @assistant.follow_up_limit_count || !conversation.can_reply?

    last_message = conversation.messages.where(message_type: [:incoming, :outgoing], private: false).reorder(created_at: :desc, id: :desc).first
    last_message if last_message&.outgoing? && last_message.sender == @assistant
  end

  def follow_up_count(conversation)
    conversation.additional_attributes.to_h[COUNT_ATTRIBUTE].to_i
  end
end
