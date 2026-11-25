# Lets the catalog search match "sofa" with "Sofá".
class EnableUnaccent < ActiveRecord::Migration[7.1]
  def change
    enable_extension 'unaccent'
  end
end
