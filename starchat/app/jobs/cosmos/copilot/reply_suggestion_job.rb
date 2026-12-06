class Cosmos::Copilot::ReplySuggestionJob < ApplicationJob
  # A new thread is created inside a transaction. Enqueued before the commit, the job cannot find the thread and fails
  # until Sidekiq retries it.
  self.enqueue_after_transaction_commit = true

  queue_as :default

  retry_on Cosmos::Copilot::ReplySuggestionService::GenerationError, wait: 3.seconds, attempts: 3 do |job, _error|
    job.send(:persist_failure_response)
  end

  def perform(assistant:, conversation_id:, user_id:, copilot_thread_id:)
    Rails.logger.info("#{self.class.name} Copilot reply suggestion job for assistant_id=#{assistant.id} user_id=#{user_id}")

    @reply_suggestion_service = Cosmos::Copilot::ReplySuggestionService.new(
      assistant: assistant,
      conversation_id: conversation_id,
      user_id: user_id,
      copilot_thread_id: copilot_thread_id
    )
    @reply_suggestion_service.generate_response
  rescue Cosmos::Copilot::ReplySuggestionService::GenerationError
    raise
  rescue StandardError => e
    # Any other failure still settles the thread with a message, or the Copilot panel keeps loading.
    raise unless @reply_suggestion_service

    StarchatsExceptionTracker.new(e, account: assistant.account).capture_exception
    persist_failure_response
  end

  private

  def persist_failure_response
    @reply_suggestion_service.persist_failure_response
  end
end
