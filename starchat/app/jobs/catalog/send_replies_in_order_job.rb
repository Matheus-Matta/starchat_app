# Sends the messages of a Cosmos reply one after another, so the customer gets the photos and
# product cards before the text and buttons: sent each in its own job, a text overtakes a photo
# still uploading.
class Catalog::SendRepliesInOrderJob < ApplicationJob
  # Its own queue and worker (sidekiq_cosmos), so customer replies never wait behind other jobs.
  queue_as :cosmos

  # WhatsApp still delivers a photo for a moment after taking it, so the message after it waits.
  MEDIA_GAP = 1.second

  def perform(message_ids)
    messages = Message.where(id: message_ids).includes(:attachments).index_by(&:id).values_at(*message_ids).compact
    messages.each_with_index do |message, index|
      sleep(MEDIA_GAP) if index.positive? && messages[index - 1].attachments.any?
      SendReplyJob.perform_now(message.id)
    end
  end
end
