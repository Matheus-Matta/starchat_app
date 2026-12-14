# Sends the messages of a Cosmos reply one after another, so the customer gets the photos and
# product cards before the text and buttons: sent each in its own job, a text overtakes a photo
# still uploading.
class Catalog::SendRepliesInOrderJob < ApplicationJob
  queue_as :high

  def perform(message_ids)
    message_ids.each { |id| SendReplyJob.perform_now(id) }
  end
end
