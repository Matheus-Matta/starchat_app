# == Schema Information
#
# Table name: catalog_coupon_categories
#
#  id          :bigint           not null, primary key
#  excluded    :boolean          default(FALSE), not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  category_id :bigint           not null
#  coupon_id   :bigint           not null
#
# Indexes
#
#  index_catalog_coupon_categories_on_category_id                (category_id)
#  index_catalog_coupon_categories_on_coupon_id_and_category_id  (coupon_id,category_id) UNIQUE
#
class Catalog::CouponCategory < ApplicationRecord
  self.table_name = 'catalog_coupon_categories'

  belongs_to :coupon, class_name: 'Catalog::Coupon', inverse_of: :coupon_categories
  belongs_to :category, class_name: 'Catalog::Category'
end
