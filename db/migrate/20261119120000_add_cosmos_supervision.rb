# Cosmos supervision: the rules human agents are reviewed against, and the Copilot threads
# it writes to (an admin's supervision alerts, an agent's automatic reply suggestions).
class AddCosmosSupervision < ActiveRecord::Migration[7.1]
  def change
    add_column :cosmos_assistants, :supervision_rules, :jsonb, default: [], null: false

    add_column :copilot_threads, :thread_type, :integer, default: 0, null: false
    add_column :copilot_threads, :conversation_id, :bigint
    add_index :copilot_threads, [:user_id, :assistant_id, :thread_type]
  end
end
