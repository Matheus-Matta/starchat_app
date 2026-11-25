class CreateCatalogOrders < ActiveRecord::Migration[7.1]
  def change
    create_table :catalog_orders do |t|
      t.references :account, null: false, index: false
      t.integer :number, null: false
      t.references :conversation
      t.references :contact
      t.references :inbox, index: false
      t.references :cart, index: false
      t.references :created_by, index: false
      t.references :seller, index: false
      t.string :source, null: false
      t.string :status, null: false, default: 'open'
      t.string :payment_status, null: false, default: 'pending'
      t.string :fulfillment_status, null: false, default: 'pending'
      t.string :overall_status, null: false, default: 'open'
      t.string :customer_name
      t.string :customer_document
      t.jsonb :delivery_address
      t.jsonb :billing_address
      t.jsonb :freight
      t.decimal :subtotal, precision: 14, scale: 2, null: false, default: 0
      t.decimal :discount, precision: 14, scale: 2, null: false, default: 0
      t.decimal :freight_value, precision: 14, scale: 2, null: false, default: 0
      t.decimal :total, precision: 14, scale: 2, null: false, default: 0
      t.decimal :paid_amount, precision: 14, scale: 2, null: false, default: 0
      t.text :notes
      t.text :cancel_reason
      t.datetime :customer_ordered_at
      t.datetime :confirmed_at
      t.datetime :ready_at
      t.datetime :shipped_at
      t.datetime :delivered_at
      t.datetime :cancelled_at
      t.jsonb :history, null: false, default: []
      t.timestamps
    end
    add_index :catalog_orders, [:account_id, :number], unique: true
    add_index :catalog_orders, [:account_id, :overall_status, :created_at]

    create_table :catalog_order_items do |t|
      t.references :order, null: false
      t.references :variant
      t.references :parent_item
      t.integer :position, null: false, default: 0
      t.string :kind, null: false, default: 'product'
      t.string :sku, null: false
      t.string :name, null: false
      t.string :unit
      t.decimal :quantity, precision: 14, scale: 3, null: false, default: 1
      t.decimal :unit_price, precision: 14, scale: 2, null: false
      t.decimal :total, precision: 14, scale: 2, null: false
      t.timestamps
    end
  end
end
