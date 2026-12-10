json.extract! coupon, :id, :code, :name, :description, :discount_type, :value, :active, :starts_at, :ends_at, :weekdays, :start_time,
              :end_time, :usage_limit, :usage_limit_per_customer, :min_subtotal, :max_subtotal, :min_quantity, :max_quantity,
              :min_item_price, :max_item_price, :product_scope, :first_order_only, :exclude_promotional
included, excluded = coupon.coupon_products.partition { |link| !link.excluded }
json.products(included.map { |link| link.product.slice(:id, :name) })
json.excluded_products(excluded.map { |link| link.product.slice(:id, :name) })
json.category_ids coupon.category_ids
json.excluded_category_ids coupon.excluded_category_ids
json.uses uses.fetch(coupon.id, 0)
