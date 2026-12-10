class AddCommerceFieldsToCatalogVariants < ActiveRecord::Migration[7.1]
  def change
    change_table :catalog_variants, bulk: true do |t|
      # "From R$ 1.999 for R$ 1.499": the list price shown crossed out.
      t.decimal :compare_at_price, precision: 14, scale: 2
      t.decimal :cost, precision: 14, scale: 2
      # The promotional price only holds inside this period; open ends hold forever.
      t.datetime :promotion_starts_at
      t.datetime :promotion_ends_at
      t.string :barcode
      t.decimal :weight, precision: 14, scale: 3
      t.decimal :length, precision: 10, scale: 2
      t.decimal :width, precision: 10, scale: 2
      t.decimal :height, precision: 10, scale: 2
      # Keeps selling without stock, as made to order.
      t.boolean :backorder, null: false, default: false
      t.decimal :min_stock, precision: 14, scale: 3
    end
    add_index :catalog_variants, [:account_id, :barcode], unique: true, where: 'barcode IS NOT NULL'
  end
end
