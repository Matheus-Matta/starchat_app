class AddEmbeddingToCatalogProducts < ActiveRecord::Migration[7.1]
  def change
    add_column :catalog_products, :embedding, :vector, limit: 1536
    add_index :catalog_products, :embedding, using: :ivfflat, opclass: :vector_cosine_ops
  end
end
