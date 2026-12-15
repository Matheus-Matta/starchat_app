# A sale closed from a cart, as the Starrp sale: the order keeps its own copy of the
# items, the customer document, the addresses and the freight, so later changes to the
# catalog or the contact don't rewrite it. Like Starrp it has three situations:
#
# - `status`, the order itself: open → confirmed, or cancelled. Confirming takes the stock.
# - `payment_status`, the money: from `paid_amount`, the sum of the payments, against `total`.
#   `payment_method` and `pay_on_delivery` are what the customer said they'd pay with.
# - `fulfillment_status`, the goods: pending → ready → shipped → delivered, or picked up
#   at the store when the order has no delivery address.
#
# `overall_status` sums them up until the goods reach the customer. Payment and overall
# are derived on save, so no flow forgets to update them.
# == Schema Information
#
# Table name: catalog_orders
#
#  id                  :bigint           not null, primary key
#  billing_address     :jsonb
#  cancel_reason       :text
#  cancelled_at        :datetime
#  change_for          :decimal(14, 2)
#  checkout            :jsonb
#  confirmed_at        :datetime
#  coupon_code         :string
#  customer_document   :string
#  customer_email      :string
#  customer_name       :string
#  customer_ordered_at :datetime
#  customer_phone      :string
#  delivered_at        :datetime
#  delivery_address    :jsonb
#  discount            :decimal(14, 2)   default(0.0), not null
#  freight             :jsonb
#  freight_value       :decimal(14, 2)   default(0.0), not null
#  fulfillment_status  :string           default("pending"), not null
#  history             :jsonb            not null
#  notes               :text
#  number              :integer          not null
#  overall_status      :string           default("open"), not null
#  paid_amount         :decimal(14, 2)   default(0.0), not null
#  pay_on_delivery     :boolean          default(FALSE), not null
#  payment_method      :string
#  payment_status      :string           default("pending"), not null
#  ready_at            :datetime
#  shipped_at          :datetime
#  source              :string           not null
#  status              :string           default("open"), not null
#  subtotal            :decimal(14, 2)   default(0.0), not null
#  total               :decimal(14, 2)   default(0.0), not null
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  account_id          :bigint           not null
#  cart_id             :bigint
#  contact_id          :bigint
#  conversation_id     :bigint
#  coupon_id           :bigint
#  created_by_id       :bigint
#  inbox_id            :bigint
#  seller_id           :bigint
#
# Indexes
#
#  idx_on_account_id_overall_status_created_at_598c500427  (account_id,overall_status,created_at)
#  index_catalog_orders_on_account_id_and_number           (account_id,number) UNIQUE
#  index_catalog_orders_on_contact_id                      (contact_id)
#  index_catalog_orders_on_conversation_id                 (conversation_id)
#  index_catalog_orders_on_coupon_id                       (coupon_id)
#
class Catalog::Order < ApplicationRecord
  self.table_name = 'catalog_orders'

  STATUSES = %w[open confirmed cancelled].freeze
  SOURCES = %w[agent ai].freeze
  PAYMENT_STATUSES = %w[pending partial paid cancelled].freeze
  FULFILLMENT_STATUSES = %w[pending ready shipped delivered picked_up cancelled].freeze
  OVERALL_STATUSES = %w[open awaiting_payment awaiting_picking ready in_transit completed cancelled].freeze

  belongs_to :account
  belongs_to :conversation, optional: true
  belongs_to :contact, optional: true
  belongs_to :inbox, optional: true
  belongs_to :cart, class_name: 'Catalog::Cart', optional: true, inverse_of: :order
  belongs_to :coupon, class_name: 'Catalog::Coupon', optional: true, inverse_of: :orders
  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :seller, class_name: 'User', optional: true
  has_many :items, -> { order(:position, :id) }, class_name: 'Catalog::OrderItem', dependent: :destroy, inverse_of: :order
  has_many :payments, -> { order(:paid_at, :id) }, class_name: 'Catalog::OrderPayment', dependent: :destroy, inverse_of: :order
  has_many :shipments, -> { order(:id) }, class_name: 'Catalog::OrderShipment', dependent: :delete_all, inverse_of: :order
  # Documents of the sale: receipts, invoices, signed delivery notes.
  has_many_attached :attachments

  validates :number, presence: true, uniqueness: { scope: :account_id }
  validates :status, inclusion: { in: STATUSES }
  validates :source, inclusion: { in: SOURCES }
  validates :fulfillment_status, inclusion: { in: FULFILLMENT_STATUSES }
  validates :discount, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: :items_and_freight }
  validates :paid_amount, numericality: { greater_than_or_equal_to: 0 }
  validates :payment_method, inclusion: { in: Catalog::OrderPayment::METHODS }, allow_nil: true

  before_validation :derive_statuses
  # A link for an amount the order no longer owes could still be paid on top of the balance.
  after_update_commit :close_stale_checkout, if: -> { (saved_change_to_total? || saved_change_to_paid_amount? || saved_change_to_status?) }
  after_create_commit { Rails.configuration.dispatcher.dispatch(Events::Types::CATALOG_ORDER_CREATED, Time.zone.now, order: self) }
  after_update_commit :dispatch_update_events

  scope :newest_first, -> { order(number: :desc) }

  def delivers?
    delivery_address.present?
  end

  def balance_due
    [total - paid_amount, 0].max
  end

  def current_checkout
    return if status == 'cancelled' || !balance_due.positive?

    checkout if checkout&.dig('amount').to_d == balance_due
  end

  def items_and_freight
    subtotal + freight_value
  end

  # Tells the customer in the order's conversation, in the account language.
  def message_customer(key, sender:)
    return unless conversation

    content = I18n.with_locale(account.locale) { I18n.t("catalog.order.#{key}", number: number, total: Catalog.format_price(total)) }
    conversation.messages.create!(message_type: :outgoing, account_id: account_id, inbox_id: conversation.inbox_id, sender: sender,
                                  content: content, content_attributes: { catalog_generated: true })
  end

  def message_tracking(shipment, sender:)
    return unless conversation

    content = I18n.with_locale(account.locale) do
      [I18n.t('catalog.order.tracking_message', number: number, carrier: shipment.carrier.presence || I18n.t('catalog.order.no_carrier')),
       (I18n.t('catalog.order.tracking_code', code: shipment.tracking_code) if shipment.tracking_code.present?),
       shipment.tracking_url.presence].compact.join("\n")
    end
    conversation.messages.create!(message_type: :outgoing, account_id: account_id, inbox_id: conversation.inbox_id, sender: sender,
                                  content: content, content_attributes: { catalog_generated: true })
  end

  def webhook_data
    slice(:id, :account_id, :number, :source, :status, :payment_status, :fulfillment_status, :overall_status, :customer_name,
          :customer_document, :delivery_address, :billing_address, :freight, :subtotal, :discount, :coupon_code, :freight_value,
          :total, :paid_amount, :payment_method, :pay_on_delivery, :change_for, :notes, :cancel_reason, :customer_ordered_at,
          :confirmed_at, :ready_at, :shipped_at, :delivered_at, :cancelled_at, :created_at, :updated_at).merge(
            balance_due: balance_due,
            conversation_id: conversation&.display_id,
            inbox_id: inbox_id,
            contact: contact&.slice(:id, :name, :email, :phone_number),
            seller: seller&.slice(:id, :name, :email),
            items: items.map { |item| item.slice(:id, :variant_id, :parent_item_id, :kind, :sku, :name, :unit, :quantity, :unit_price, :total) },
            payments: payments.map { |payment| payment.slice(:id, :payment_method, :amount, :tendered_amount, :change_amount, :reference, :paid_at) },
            shipments: shipments.map do |shipment|
              shipment.slice(:id, :status, :carrier, :tracking_code, :tracking_url, :shipped_at, :delivered_at, :notes)
            end
          )
  end

  private

  # A shipment change touches the order, so it also sends an update, with no changed columns.
  def dispatch_update_events
    changed_attributes = previous_changes.except('updated_at', 'history')
    Rails.configuration.dispatcher.dispatch(Events::Types::CATALOG_ORDER_UPDATED, Time.zone.now, order: self, changed_attributes: changed_attributes)
    return unless saved_change_to_overall_status?

    Rails.configuration.dispatcher.dispatch(Events::Types::CATALOG_ORDER_STATUS_CHANGED, Time.zone.now,
                                            order: self, changed_attributes: changed_attributes.slice('overall_status'))
  end

  def close_stale_checkout
    mp_order_id = checkout&.dig('mp_order_id')
    return if mp_order_id.blank? || current_checkout

    Catalog::MercadoPagoCheckoutCloseJob.perform_later(account_id, mp_order_id)
  end

  def derive_statuses
    self.total = items_and_freight - discount.to_d
    self.payment_status = derive_payment_status
    self.fulfillment_status = 'cancelled' if status == 'cancelled'
    self.overall_status = derive_overall_status
  end

  def derive_payment_status
    return 'cancelled' if status == 'cancelled'
    # A total discounted to zero has nothing left to pay.
    return 'paid' if paid_amount >= total
    return 'partial' if paid_amount.positive?

    'pending'
  end

  def derive_overall_status
    return 'cancelled' if status == 'cancelled'
    # Paid in full, an open order only waits for the team to confirm it.
    return paid_amount.positive? && balance_due.positive? ? 'awaiting_payment' : 'open' if status == 'open'

    { 'pending' => 'awaiting_picking', 'ready' => 'ready', 'shipped' => 'in_transit' }.fetch(fulfillment_status, 'completed')
  end
end
