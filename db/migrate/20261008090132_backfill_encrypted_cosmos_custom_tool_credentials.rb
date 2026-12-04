class BackfillEncryptedCosmosCustomToolCredentials < ActiveRecord::Migration[7.2]
  def up
    return unless StarchatsApp.enterprise? && Starchats.encryption_configured?

    Cosmos::CustomTool.find_each(&:encrypt)
  end

  def down
    return unless StarchatsApp.enterprise? && Starchats.encryption_configured?

    Cosmos::CustomTool.find_each(&:decrypt)
  end
end
