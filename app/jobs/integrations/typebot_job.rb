# Runs a Typebot step for one conversation at a time, so quick customer messages don't start two sessions or
# answer out of turn. A resolved conversation drops its session: the next message starts the flow again.
class Integrations::TypebotJob < MutexApplicationJob
  # Bot replies run on the cosmos queue's own workers: a step sleeps through Wait blocks, which on the shared
  # medium workers would hold up everything else there.
  queue_as :cosmos
  # A job waits for the step before it, which with Wait blocks can take a few minutes; a customer message sent
  # during that step is then dropped by the processor.
  retry_on LockAcquisitionError, wait: 3.seconds, attempts: 100

  # Covers a step with its Wait blocks (10 seconds each, see ReplyBuilder::MAX_WAIT) and media uploads.
  LOCK_TIMEOUT = 5.minutes

  def perform(hook, event_name, event_data)
    message = event_data[:message]
    return if message && Integrations::Typebot::ProcessorService.album_continues?(message)

    conversation = event_data[:conversation] || message.conversation
    with_lock(format(::Redis::Alfred::TYPEBOT_CONVERSATION_MUTEX, conversation_id: conversation.id), LOCK_TIMEOUT) do
      if event_name == 'conversation.resolved'
        Integrations::Typebot::ProcessorService.write_state(conversation, nil)
      else
        Integrations::Typebot::ProcessorService.new(event_name: event_name, hook: hook, event_data: event_data).perform
      end
    end
  end
end
