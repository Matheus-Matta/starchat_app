json.partial! 'api/v1/models/catalog/coupon', coupon: @coupon, uses: { @coupon.id => @coupon.uses.count }
