class AddCheckoutToCatalogOrders < ActiveRecord::Migration[7.1]
  def change
    add_column :catalog_orders, :checkout, :jsonb
  end
end
