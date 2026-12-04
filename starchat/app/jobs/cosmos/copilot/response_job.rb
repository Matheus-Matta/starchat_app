class Cosmos::Copilot::ResponseJob < ApplicationJob
  queue_as :default

  def perform(assistant:, conversation_id:, user_id:, copilot_thread_id:, message:)
    Rails.logger.info("#{self.class.name} Copilot response job for assistant_id=#{assistant.id} user_id=#{user_id}")
    copilot_thread = CopilotThread.find(copilot_thread_id)
    last_message_id = copilot_thread.copilot_messages.maximum(:id)

    begin
      generate_chat_response(
        assistant: assistant,
        conversation_id: conversation_id,
        user_id: user_id,
        copilot_thread_id: copilot_thread_id,
        message: message
      )
    rescue StandardError => e
      # Without an assistant message the thread never settles and the panel keeps loading.
      StarchatsExceptionTracker.new(e, account: assistant.account).capture_exception
      # A step after the answer (e.g. the usage count) may fail once the answer is already saved.
      return if copilot_thread.copilot_messages.assistant.exists?(['id > ?', last_message_id])

      locale = copilot_thread.user.ui_settings&.dig('locale').presence || assistant.account.locale
      copilot_thread.copilot_messages.create!(message_type: :assistant, message: { content: I18n.t('cosmos.copilot_failed', locale: locale) })
    end
  end

  private

  def generate_chat_response(assistant:, conversation_id:, user_id:, copilot_thread_id:, message:)
    Cosmos::Copilot::ChatService.new(
      assistant,
      user_id: user_id,
      copilot_thread_id: copilot_thread_id,
      conversation_id: conversation_id
    ).generate_response(message)
  end
end
