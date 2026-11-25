class AddAccountForeignKeyToLlmUsageRecords < ActiveRecord::Migration[7.1]
  def up
    # Usage rows of accounts deleted outside Rails would make the constraint fail to validate.
    execute <<~SQL.squish
      DELETE FROM llm_usage_records
      WHERE NOT EXISTS (SELECT 1 FROM accounts WHERE accounts.id = llm_usage_records.account_id)
    SQL

    # Added unvalidated, then validated, so the table isn't locked against writes during the scan.
    add_foreign_key :llm_usage_records, :accounts, validate: false
    validate_foreign_key :llm_usage_records, :accounts
  end

  def down
    remove_foreign_key :llm_usage_records, :accounts
  end
end
