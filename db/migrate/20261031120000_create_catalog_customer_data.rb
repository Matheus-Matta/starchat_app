class CreateCatalogCustomerData < ActiveRecord::Migration[7.1]
  def change
    create_table :catalog_customer_profiles do |t|
      t.references :account, null: false, index: false
      t.references :contact, null: false, index: { unique: true }
      t.string :person_type, null: false, default: 'individual'
      t.string :document
      t.string :document_source
      t.boolean :billing_same_as_delivery, null: false, default: true
      t.timestamps
    end
    # The same person may come from several channels, so a document isn't unique.
    add_index :catalog_customer_profiles, [:account_id, :document]

    create_table :catalog_customer_addresses do |t|
      t.references :account, null: false, index: false
      t.references :contact, null: false
      t.string :label, null: false, default: ''
      t.string :zip_code, null: false
      t.string :street, null: false
      t.string :number
      t.string :complement
      t.string :district
      t.string :city, null: false
      t.string :city_ibge
      t.string :state, null: false
      t.string :reference
      t.boolean :is_default, null: false, default: false
      t.boolean :is_billing, null: false, default: false
      t.timestamps
    end

    change_table :catalog_carts, bulk: true do |t|
      t.string :customer_document
      t.jsonb :delivery_address
      t.jsonb :billing_address
      t.jsonb :freight_options, null: false, default: []
      t.jsonb :freight
      t.datetime :freight_quoted_at
    end
  end
end
