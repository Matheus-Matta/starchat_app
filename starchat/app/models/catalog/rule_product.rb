# == Schema Information
#
# Table name: catalog_rule_products
#
#  id         :bigint           not null, primary key
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  product_id :bigint           not null
#  rule_id    :bigint           not null
#
# Indexes
#
#  index_catalog_rule_products_on_product_id              (product_id)
#  index_catalog_rule_products_on_rule_id_and_product_id  (rule_id,product_id) UNIQUE
#
class Catalog::RuleProduct < ApplicationRecord
  self.table_name = 'catalog_rule_products'

  belongs_to :rule, class_name: 'Catalog::Rule', inverse_of: :rule_products
  belongs_to :product, class_name: 'Catalog::Product'
end
