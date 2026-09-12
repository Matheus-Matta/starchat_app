class Migration::CopyCosmosAutoResolveModeToAssistantsJob < ApplicationJob
  queue_as :async_database_migration

  def perform
    Cosmos::Assistant.includes(:account).find_each do |assistant|
      assistant.with_lock do
        next if assistant.config.key?('auto_resolve_mode')

        config = assistant.config.merge('auto_resolve_mode' => assistant.account.cosmos_auto_resolve_mode)
        assistant.update!(config: config)
      end
    end
  end
end
