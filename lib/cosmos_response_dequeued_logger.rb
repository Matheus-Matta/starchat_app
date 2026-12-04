# Records the Sidekiq fetch boundary for Cosmos response jobs without logging every job.
class CosmosResponseDequeuedLogger
  JOB_CLASS = 'Cosmos::Conversation::ResponseBuilderJob'.freeze

  def call(_worker, job, queue)
    log_dequeued(job, queue) if cosmos_response_job_with_message?(job)
    yield
  end

  private

  def log_dequeued(job, queue)
    active_job_id = job.dig('args', 0, 'job_id')
    responding_to_message_id = job.dig('args', 0, 'arguments', 2)
    Sidekiq.logger.info(
      "[COSMOS][ResponseLifecycle] event=job_dequeued active_job_id=#{active_job_id} provider_job_id=#{job['jid']} " \
      "responding_to_message_id=#{responding_to_message_id} queue=#{queue}"
    )
  end

  # Every scheduled response job carries the message it answers, in v1 and v2 alike.
  def cosmos_response_job_with_message?(job)
    return false unless job['wrapped'] == JOB_CLASS

    !job.dig('args', 0, 'arguments', 2).nil?
  end
end
