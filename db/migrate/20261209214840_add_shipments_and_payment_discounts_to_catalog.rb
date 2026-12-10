class AddShipmentsAndPaymentDiscountsToCatalog < ActiveRecord::Migration[7.1]
  def change
    # Charged when a distance table can't locate the CEP; without it the table doesn't quote.
    add_column :catalog_freight_tables, :reserve_value, :decimal, precision: 14, scale: 2

    # The packages of an order on their way, each with its carrier and tracking.
    create_table :catalog_order_shipments do |t|
      t.references :order, null: false
      t.string :status, null: false, default: 'pending'
      t.string :carrier
      t.string :tracking_code
      t.string :tracking_url
      t.datetime :shipped_at
      t.datetime :delivered_at
      t.text :notes
      t.timestamps
    end

    # A product's price for some payment methods: "R$ 1.200 on Pix" or "5% off on boleto".
    create_table :catalog_payment_discounts do |t|
      t.references :account, null: false, index: false
      t.references :product, null: false
      t.jsonb :payment_methods, null: false, default: []
      t.string :kind, null: false, default: 'percent'
      t.decimal :value, precision: 14, scale: 2, null: false
      t.timestamps
    end
  end
end
