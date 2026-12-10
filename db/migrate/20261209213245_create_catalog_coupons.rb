class CreateCatalogCoupons < ActiveRecord::Migration[7.1]
  def change
    create_table :catalog_coupons do |t|
      t.references :account, null: false, index: false
      t.string :code, null: false
      t.string :name, null: false
      t.text :description
      t.string :discount_type, null: false, default: 'percentage'
      t.decimal :value, precision: 14, scale: 2, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.datetime :starts_at
      t.datetime :ends_at
      # Days of the week it holds (0 = Sunday) and an "HH:MM" window; empty means any day or hour.
      t.jsonb :weekdays, null: false, default: []
      t.string :start_time
      t.string :end_time
      t.integer :usage_limit
      t.integer :usage_limit_per_customer
      t.decimal :min_subtotal, precision: 14, scale: 2
      t.decimal :max_subtotal, precision: 14, scale: 2
      t.decimal :min_quantity, precision: 14, scale: 3
      t.decimal :max_quantity, precision: 14, scale: 3
      t.decimal :min_item_price, precision: 14, scale: 2
      t.decimal :max_item_price, precision: 14, scale: 2
      t.string :product_scope, null: false, default: 'all'
      t.boolean :first_order_only, null: false, default: false
      t.boolean :exclude_promotional, null: false, default: false
      t.timestamps
    end
    # Codes are kept in capitals, so "promo10" and "PROMO10" are the same coupon.
    add_index :catalog_coupons, [:account_id, :code], unique: true

    # The products and categories a coupon holds for, or leaves out when excluded.
    create_table :catalog_coupon_products do |t|
      t.references :coupon, null: false, index: false
      t.references :product, null: false
      t.boolean :excluded, null: false, default: false
      t.timestamps
    end
    add_index :catalog_coupon_products, [:coupon_id, :product_id], unique: true

    create_table :catalog_coupon_categories do |t|
      t.references :coupon, null: false, index: false
      t.references :category, null: false
      t.boolean :excluded, null: false, default: false
      t.timestamps
    end
    add_index :catalog_coupon_categories, [:coupon_id, :category_id], unique: true

    add_reference :catalog_carts, :coupon
    add_reference :catalog_orders, :coupon
    # The code as the customer used it: the coupon may be renamed or deleted later.
    add_column :catalog_orders, :coupon_code, :string
  end
end
