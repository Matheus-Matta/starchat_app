class Internal::DispatchConversationMonitorsJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    ConversationMonitors::DispatchJob.perform_later if StarchatsApp.enterprise?
  end
end
