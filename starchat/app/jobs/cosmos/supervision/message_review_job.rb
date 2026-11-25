# Reviews a human agent's public message against the supervision rules and warns the admins
# when it breaks one.
class Cosmos::Supervision::MessageReviewJob < ApplicationJob
  queue_as :low

  discard_on ActiveJob::DeserializationError

  def perform(message)
    assistant = message.inbox.cosmos_assistant
    return unless assistant&.supervision_enabled?

    review = Cosmos::Supervision::MessageReviewService.new(message: message, assistant: assistant).perform
    return if review.blank? || review[:violations].empty?

    Cosmos::Supervision::AlertService.new(message: message, assistant: assistant, review: review).perform
  end
end
