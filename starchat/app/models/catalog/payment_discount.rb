# A product's price for some payment methods: kind "price" sets the unit price ("R$ 1.200 on
# Pix"), kind "percent" takes a share off ("5% off on bank slip"). It applies to the cart once
# the customer's payment method is one of them.
class Catalog::PaymentDiscount < ApplicationRecord
  self.table_name = 'catalog_payment_discounts'

  KINDS = %w[price percent].freeze

  belongs_to :account
  belongs_to :product, class_name: 'Catalog::Product', inverse_of: :payment_discounts

  validates :kind, inclusion: { in: KINDS }
  validates :value, numericality: { greater_than: 0 }
  # 100% would give the product away.
  validates :value, numericality: { less_than: 100 }, if: -> { kind == 'percent' }
  validate :payment_methods_are_known

  before_validation { self.account_id ||= product&.account_id }

  # What it takes off a cart line of this product.
  def discount_for(item)
    return (item.total * value / 100).round(2) if kind == 'percent'

    ([item.unit_price - value, 0].max * item.quantity).round(2)
  end

  private

  def payment_methods_are_known
    valid = payment_methods.is_a?(Array) && payment_methods.any? && (payment_methods - Catalog::OrderPayment::METHODS).empty?
    errors.add(:payment_methods, :invalid) unless valid
  end
end
