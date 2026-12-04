class AddSettingsToCosmosCustomTools < ActiveRecord::Migration[7.2]
  def change
    add_column :cosmos_custom_tools, :settings, :jsonb, default: {}, null: false
  end
end
