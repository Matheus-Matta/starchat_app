class CreateLlmUsageRecords < ActiveRecord::Migration[7.1]
  def change
    create_table :llm_usage_records do |t|
      t.references :account, null: false, index: false
      t.string :feature, null: false
      t.string :model, null: false
      t.string :credential_source, null: false
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.integer :cached_tokens, null: false, default: 0
      t.timestamps
    end

    add_index :llm_usage_records, [:account_id, :created_at]
  end
end
