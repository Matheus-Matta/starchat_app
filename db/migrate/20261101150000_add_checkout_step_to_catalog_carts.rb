class AddCheckoutStepToCatalogCarts < ActiveRecord::Migration[7.1]
  def change
    add_column :catalog_carts, :checkout_step, :string
  end
end
