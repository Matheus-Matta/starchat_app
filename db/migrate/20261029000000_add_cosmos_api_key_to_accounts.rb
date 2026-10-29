class AddCosmosApiKeyToAccounts < ActiveRecord::Migration[7.1]
  def change
    add_column :accounts, :cosmos_api_key, :text
  end
end
