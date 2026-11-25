class AddUniqueIndexOnCosmosMessageReports < ActiveRecord::Migration[7.1]
  def up
    execute <<~SQL.squish
      DELETE FROM cosmos_message_reports duplicate
      USING cosmos_message_reports kept
      WHERE duplicate.message_id = kept.message_id AND duplicate.user_id = kept.user_id AND duplicate.id > kept.id
    SQL

    remove_index :cosmos_message_reports, :message_id
    add_index :cosmos_message_reports, [:message_id, :user_id], unique: true
  end

  def down
    remove_index :cosmos_message_reports, [:message_id, :user_id]
    add_index :cosmos_message_reports, :message_id
  end
end
