class CreateCatalogTables < ActiveRecord::Migration[7.1]
  def change
    create_table :catalog_categories do |t|
      t.references :account, null: false, index: false
      t.references :parent, index: true
      t.string :name, null: false
      t.text :description
      t.integer :position, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :catalog_categories, 'account_id, COALESCE(parent_id, 0), LOWER(name)', unique: true, name: 'index_catalog_categories_uniqueness'

    create_table :catalog_brands do |t|
      t.references :account, null: false, index: false
      t.string :name, null: false
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :catalog_brands, 'account_id, LOWER(name)', unique: true, name: 'index_catalog_brands_uniqueness'

    create_table :catalog_products do |t|
      t.references :account, null: false, index: false
      t.references :category, index: true
      t.references :brand, index: true
      t.string :product_type, null: false, default: 'simple'
      t.string :sale_method, null: false, default: 'unit'
      t.string :unit, null: false, default: 'UN'
      t.string :name, null: false
      t.string :reference
      t.text :description
      t.boolean :track_stock, null: false, default: true
      t.boolean :active, null: false, default: true
      t.jsonb :metafields, null: false, default: {}
      t.timestamps
    end
    add_index :catalog_products, [:account_id, :reference], unique: true, where: 'reference IS NOT NULL'
    add_index :catalog_products, [:account_id, :active, :product_type]
    add_index :catalog_products, :name, using: :gin, opclass: :gin_trgm_ops

    create_table :catalog_variants do |t|
      t.references :account, null: false, index: false
      t.references :product, null: false, index: true
      t.string :name
      t.string :sku, null: false
      t.jsonb :options, null: false, default: {}
      t.boolean :is_default, null: false, default: false
      t.integer :position, null: false, default: 0
      t.decimal :price, precision: 14, scale: 2, null: false, default: 0
      t.decimal :promotional_price, precision: 14, scale: 2
      t.decimal :stock_quantity, precision: 14, scale: 3, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :catalog_variants, [:account_id, :sku], unique: true
    add_index :catalog_variants, :product_id, unique: true, where: 'is_default', name: 'index_catalog_variants_one_default'

    create_table :catalog_kit_components do |t|
      t.references :account, null: false, index: false
      t.references :kit, null: false, index: false
      t.references :variant, null: false, index: true
      t.decimal :quantity, precision: 14, scale: 3, null: false, default: 1
      t.timestamps
    end
    add_index :catalog_kit_components, [:kit_id, :variant_id], unique: true

    create_table :catalog_rules do |t|
      t.references :account, null: false, index: true
      t.references :suggested_product, null: false, index: true
      t.string :kind, null: false
      t.string :scope, null: false, default: 'category'
      t.integer :position, null: false, default: 10
      t.decimal :price_min, precision: 14, scale: 2
      t.decimal :price_max, precision: 14, scale: 2
      t.decimal :price, precision: 14, scale: 2
      t.boolean :active, null: false, default: true
      t.timestamps
    end

    create_table :catalog_rule_categories do |t|
      t.references :rule, null: false, index: false
      t.references :category, null: false, index: true
      t.timestamps
    end
    add_index :catalog_rule_categories, [:rule_id, :category_id], unique: true

    create_table :catalog_rule_products do |t|
      t.references :rule, null: false, index: false
      t.references :product, null: false, index: true
      t.timestamps
    end
    add_index :catalog_rule_products, [:rule_id, :product_id], unique: true
  end
end
