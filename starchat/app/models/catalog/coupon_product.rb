# == Schema Information
#
# Table name: catalog_coupon_products
#
#  id         :bigint           not null, primary key
#  excluded   :boolean          default(FALSE), not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  coupon_id  :bigint           not null
#  product_id :bigint           not null
#
# Indexes
#
#  index_catalog_coupon_products_on_coupon_id_and_product_id  (coupon_id,product_id) UNIQUE
#  index_catalog_coupon_products_on_product_id                (product_id)
#
class Catalog::CouponProduct < ApplicationRecord
  self.table_name = 'catalog_coupon_products'

  belongs_to :coupon, class_name: 'Catalog::Coupon', inverse_of: :coupon_products
  belongs_to :product, class_name: 'Catalog::Product'
end
