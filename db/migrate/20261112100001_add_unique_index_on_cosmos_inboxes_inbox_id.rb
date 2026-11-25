class AddUniqueIndexOnCosmosInboxesInboxId < ActiveRecord::Migration[7.1]
  def up
    execute <<~SQL.squish
      DELETE FROM cosmos_inboxes duplicate
      USING cosmos_inboxes kept
      WHERE duplicate.inbox_id = kept.inbox_id AND duplicate.id > kept.id
    SQL

    remove_index :cosmos_inboxes, :inbox_id
    add_index :cosmos_inboxes, :inbox_id, unique: true
  end

  def down
    remove_index :cosmos_inboxes, :inbox_id
    add_index :cosmos_inboxes, :inbox_id
  end
end
