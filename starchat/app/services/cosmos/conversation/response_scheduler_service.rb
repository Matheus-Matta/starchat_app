class Cosmos::Conversation::ResponseSchedulerService
  MAX_ATTACHMENT_WAIT_SECONDS = 4
  # A customer often writes a few messages in a row: the wait lets only the last one be answered,
  # as the job skips a message that a newer one followed. A message that arrives later still
  # discards the reply before it goes out, so the wait stays short.
  BURST_WAIT = 2.seconds

  def initialize(message:)
    @message = message
    @conversation = message.conversation
    @assistant = message.inbox.cosmos_assistant
  end

  def perform
    Cosmos::Conversation::ResponseBuilderJob.set(wait: BURST_WAIT + attachment_wait_time).perform_later(@conversation, @assistant, @message.id)
  end

  private

  def cosmos_v2_enabled?
    @conversation.account.feature_enabled?('cosmos_integration_v2')
  end

  def attachment_wait_time
    attachment_count = cosmos_v2_enabled? ? recent_attachment_count : @message.attachments.size
    [attachment_count, MAX_ATTACHMENT_WAIT_SECONDS].min.seconds
  end

  def recent_attachment_count
    maximum_wait = (MAX_ATTACHMENT_WAIT_SECONDS + 1).seconds

    @conversation.messages.incoming
                 .joins(:attachments)
                 .where(attachments: { created_at: maximum_wait.ago.. })
                 .count
  end
end
