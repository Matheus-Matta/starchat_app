class Cosmos::Conversation::ContactMessageTranslationJob < ApplicationJob
  queue_as :default

  def perform(message, target_language)
    Cosmos::Conversation::ContactMessageTranslationService.new(message: message, target_language: target_language).perform
  end
end
