class AddPaymentsToCatalogOrders < ActiveRecord::Migration[7.1]
  def change
    change_table :catalog_carts, bulk: true do |t|
      t.string :payment_method
      t.boolean :pay_on_delivery, null: false, default: false
      t.decimal :change_for, precision: 14, scale: 2
    end

    change_table :catalog_orders, bulk: true do |t|
      t.string :payment_method
      t.boolean :pay_on_delivery, null: false, default: false
      t.decimal :change_for, precision: 14, scale: 2
    end

    create_table :catalog_order_payments do |t|
      t.references :order, null: false
      t.references :created_by, index: false
      t.string :payment_method, null: false
      t.decimal :amount, precision: 14, scale: 2, null: false
      t.decimal :tendered_amount, precision: 14, scale: 2
      t.decimal :change_amount, precision: 14, scale: 2, null: false, default: 0
      t.string :reference
      t.datetime :paid_at, null: false
      t.timestamps
    end
  end
end
