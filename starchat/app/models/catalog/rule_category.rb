# == Schema Information
#
# Table name: catalog_rule_categories
#
#  id          :bigint           not null, primary key
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  category_id :bigint           not null
#  rule_id     :bigint           not null
#
# Indexes
#
#  index_catalog_rule_categories_on_category_id              (category_id)
#  index_catalog_rule_categories_on_rule_id_and_category_id  (rule_id,category_id) UNIQUE
#
class Catalog::RuleCategory < ApplicationRecord
  self.table_name = 'catalog_rule_categories'

  belongs_to :rule, class_name: 'Catalog::Rule', inverse_of: :rule_categories
  belongs_to :category, class_name: 'Catalog::Category'
end
