# Reviews a human agent's public messages against the supervision rules and warns the admins
# about each one that breaks a rule. It waits for the agent to pause, then reviews every message
# they sent in a row, so a conversation costs one review per pause instead of one per message.
class Cosmos::Supervision::MessageReviewJob < ApplicationJob
  queue_as :low

  # Agent messages less than this apart are one run, reviewed together once the agent pauses.
  REVIEW_DELAY = 3.minutes
  # A longer run is reviewed in parts of this size, one call and one credit each, so a prompt stays bounded.
  MAX_MESSAGES = 30

  discard_on ActiveJob::DeserializationError

  # Every public message a user sent is part of a run and gets a job, even one supervision doesn't
  # read (a catalog card, an image, a meeting): the run may end at it. Any content type, as deleting a
  # message turns it into text.
  def self.run_member?(message)
    message.outgoing? && !message.private? && message.sender_type == 'User'
  end

  def perform(message)
    assistant = message.inbox.cosmos_assistant
    # Each review uses a Cosmos response credit, as a reply suggestion does.
    return unless assistant&.supervision_enabled? && message.inbox.cosmos_active?
    # The job of the next message in the run reviews this one with it.
    return if followed_in_run?(message)

    inbox = message.inbox
    run_ending_at(message).each_slice(MAX_MESSAGES) do |messages|
      # Each part uses a credit: a long run stops where the credits end.
      break unless inbox.cosmos_active?

      review(messages, assistant, inbox.account)
    end
  end

  private

  # `account` is the inbox's, so the credit check before the next part sees this part's credit.
  def review(messages, assistant, account)
    reviews = Cosmos::Supervision::MessageReviewService.new(messages: messages, assistant: assistant).perform
    return if reviews.nil?

    account.increment_response_usage
    reviews.each do |reviewed, review|
      Cosmos::Supervision::AlertService.new(message: reviewed, assistant: assistant, review: review).perform
    end
  end

  def followed_in_run?(message)
    agent_messages(message).where('messages.id > ?', message.id).exists?(['messages.created_at < ?', message.created_at + REVIEW_DELAY])
  end

  # The reviewable messages of the run that ends at this one, oldest first. The run is made of every
  # message a user sent, so one deleted or sent by the catalog meanwhile doesn't split it or leave
  # part of it to a job that was already skipped.
  def run_ending_at(message)
    run = []
    previous = message
    agent_messages(message).where('messages.id <= ?', message.id).reorder(nil).find_each(order: :desc) do |candidate|
      break if previous.created_at - candidate.created_at >= REVIEW_DELAY

      run << candidate if Cosmos::Supervision::MessageReviewService.reviewable?(candidate)
      previous = candidate
    end
    run.reverse
  end

  # The run members of the conversation, as `run_member?` picks them.
  def agent_messages(message)
    message.conversation.messages.where(message_type: :outgoing, private: false, sender_type: 'User').includes(:sender)
  end
end
