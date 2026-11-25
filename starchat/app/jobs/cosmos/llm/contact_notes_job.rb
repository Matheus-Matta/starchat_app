# Writes the contact notes of a resolved conversation. It runs apart from the event listeners,
# so a slow or failing LLM call can't hold the critical queue or stop the other listeners.
class Cosmos::Llm::ContactNotesJob < ApplicationJob
  queue_as :low

  def perform(conversation, assistant)
    return unless conversation.inbox.cosmos_active?
    return if assistant.config['feature_memory'].blank?

    Cosmos::Llm::ContactNotesService.new(assistant, conversation).generate_and_update_notes
  end
end
