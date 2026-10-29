class CreateCatalogCarts < ActiveRecord::Migration[7.1]
  def change
    create_table :catalog_carts do |t|
      t.references :account, null: false, index: true
      t.references :conversation, null: false, index: false
      t.references :contact, index: true
      t.references :inbox, index: true
      t.string :status, null: false, default: 'open'
      t.string :source, null: false
      t.datetime :customer_ordered_at
      t.datetime :sent_at
      t.timestamps
    end
    add_index :catalog_carts, :conversation_id, unique: true, where: "status = 'open'", name: 'index_catalog_carts_one_open_per_conversation'

    create_table :catalog_cart_items do |t|
      t.references :cart, null: false, index: true
      t.references :variant, index: true
      t.references :parent_item, index: true
      t.string :kind, null: false, default: 'product'
      t.string :sku, null: false
      t.string :name, null: false
      t.decimal :quantity, precision: 14, scale: 3, null: false, default: 1
      t.decimal :unit_price, precision: 14, scale: 2, null: false
      t.string :added_by, null: false
      t.timestamps
    end
  end
end
