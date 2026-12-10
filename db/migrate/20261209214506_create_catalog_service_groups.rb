class CreateCatalogServiceGroups < ActiveRecord::Migration[7.1]
  def change
    # Services the customer picks one of for each item: "Assembly" is Simple or Complete.
    create_table :catalog_service_groups do |t|
      t.references :account, null: false, index: false
      t.string :name, null: false
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :catalog_service_groups, 'account_id, lower(name)', unique: true, name: 'index_catalog_service_groups_uniqueness'

    add_reference :catalog_products, :service_group
    # A service rule that adds its service with every product it reaches, instead of suggesting it.
    add_column :catalog_rules, :automatic, :boolean, null: false, default: false
    # Added by an automatic rule: it follows the quantity of the item it hangs from.
    add_column :catalog_cart_items, :automatic, :boolean, null: false, default: false
  end
end
