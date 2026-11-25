class CreateCatalogFreightTables < ActiveRecord::Migration[7.1]
  def change
    create_table :catalog_freight_tables do |t|
      t.references :account, null: false, index: false
      t.string :name, null: false
      t.string :kind, null: false, default: 'zip_range'
      t.integer :lead_days, null: false, default: 0
      t.string :origin_zip
      t.decimal :price_per_km, precision: 14, scale: 2
      t.decimal :fixed_fee, precision: 14, scale: 2, null: false, default: 0
      t.decimal :min_value, precision: 14, scale: 2, null: false, default: 0
      t.decimal :max_distance_km, precision: 8, scale: 1
      t.integer :position, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :catalog_freight_tables, 'account_id, lower(name)', unique: true, name: 'index_catalog_freight_tables_uniqueness'

    create_table :catalog_freight_zip_ranges do |t|
      t.references :freight_table, null: false, foreign_key: { to_table: :catalog_freight_tables, on_delete: :cascade }
      t.string :zip_start, null: false
      t.string :zip_end, null: false
      t.decimal :value, precision: 14, scale: 2, null: false
      t.integer :lead_days
      t.string :label
      t.timestamps
    end

    # Public geo data, shared by every account: each CEP and route is looked up once.
    create_table :catalog_zip_coordinates do |t|
      t.string :zip_code, null: false, index: { unique: true }
      t.decimal :latitude, precision: 10, scale: 7, null: false
      t.decimal :longitude, precision: 10, scale: 7, null: false
      t.string :source, null: false
      t.timestamps
    end

    create_table :catalog_zip_distances do |t|
      t.string :origin, null: false
      t.string :destination, null: false
      t.decimal :km, precision: 8, scale: 1, null: false
      t.timestamps
    end
    add_index :catalog_zip_distances, [:origin, :destination], unique: true
  end
end
