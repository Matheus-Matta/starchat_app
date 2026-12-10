# A package of the order on its way: the carrier, its tracking and when it left and arrived.
class Catalog::OrderShipment < ApplicationRecord
  self.table_name = 'catalog_order_shipments'

  STATUSES = %w[pending in_transit delivered returned].freeze

  belongs_to :order, class_name: 'Catalog::Order', inverse_of: :shipments, touch: true

  validates :status, inclusion: { in: STATUSES }
  validates :tracking_url, format: { with: %r{\Ahttps?://}i }, allow_blank: true
end
