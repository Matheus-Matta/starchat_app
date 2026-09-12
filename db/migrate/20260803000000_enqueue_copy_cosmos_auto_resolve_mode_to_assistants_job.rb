class EnqueueCopyCosmosAutoResolveModeToAssistantsJob < ActiveRecord::Migration[7.1]
  def up
    Migration::CopyCosmosAutoResolveModeToAssistantsJob.perform_later if StarchatsApp.enterprise?
  end

  def down; end
end
