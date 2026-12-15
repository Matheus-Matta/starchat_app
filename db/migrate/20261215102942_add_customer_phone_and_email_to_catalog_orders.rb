class AddCustomerPhoneAndEmailToCatalogOrders < ActiveRecord::Migration[8.0]
  def change
    add_column :catalog_orders, :customer_phone, :string
    add_column :catalog_orders, :customer_email, :string
  end
end
