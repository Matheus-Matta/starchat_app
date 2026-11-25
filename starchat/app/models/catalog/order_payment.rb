# Money received for an order, as a Starrp payment: the method, the amount it takes off
# the order and, in cash, what the customer handed over and the change. A Pix or card
# receipt can be attached to it.
# == Schema Information
#
# Table name: catalog_order_payments
#
#  id              :bigint           not null, primary key
#  amount          :decimal(14, 2)   not null
#  change_amount   :decimal(14, 2)   default(0.0), not null
#  paid_at         :datetime         not null
#  payment_method  :string           not null
#  reference       :string
#  tendered_amount :decimal(14, 2)
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  created_by_id   :bigint
#  order_id        :bigint           not null
#
# Indexes
#
#  index_catalog_order_payments_on_order_id  (order_id)
#
class Catalog::OrderPayment < ApplicationRecord
  self.table_name = 'catalog_order_payments'

  # The methods of a Brazilian point of sale.
  METHODS = %w[pix cash credit_card debit_card bank_slip bank_transfer voucher other].freeze

  belongs_to :order, class_name: 'Catalog::Order', inverse_of: :payments
  belongs_to :created_by, class_name: 'User', optional: true
  has_one_attached :receipt

  validates :payment_method, inclusion: { in: METHODS }
  validates :amount, numericality: { greater_than: 0 }
  validates :tendered_amount, numericality: { greater_than_or_equal_to: :amount }, allow_nil: true
  validates :tendered_amount, absence: true, unless: :cash?

  before_validation { self.change_amount = tendered_amount ? tendered_amount - amount.to_d : 0 }

  def cash?
    payment_method == 'cash'
  end
end
