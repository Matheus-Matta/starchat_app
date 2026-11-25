# What a customer is putting together in a conversation. Each conversation has at most
# one open cart; it closes when it becomes an order (Catalog::OrderService) or is dropped.
# == Schema Information
#
# Table name: catalog_carts
#
#  id                  :bigint           not null, primary key
#  billing_address     :jsonb
#  change_for          :decimal(14, 2)
#  checkout_step       :string
#  customer_document   :string
#  customer_ordered_at :datetime
#  delivery_address    :jsonb
#  freight             :jsonb
#  freight_options     :jsonb            not null
#  freight_quoted_at   :datetime
#  pay_on_delivery     :boolean          default(FALSE), not null
#  payment_method      :string
#  sent_at             :datetime
#  source              :string           not null
#  status              :string           default("open"), not null
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  account_id          :bigint           not null
#  contact_id          :bigint
#  conversation_id     :bigint           not null
#  inbox_id            :bigint
#
# Indexes
#
#  index_catalog_carts_on_account_id              (account_id)
#  index_catalog_carts_on_contact_id              (contact_id)
#  index_catalog_carts_on_inbox_id                (inbox_id)
#  index_catalog_carts_one_open_per_conversation  (conversation_id) UNIQUE WHERE ((status)::text = 'open'::text)
#
class Catalog::Cart < ApplicationRecord
  self.table_name = 'catalog_carts'

  STATUSES = %w[open closed].freeze
  # Where Cosmos is in closing the sale (Catalog::SalesFlowService); nil while the customer shops.
  CHECKOUT_STEPS = %w[address freight review payment delivery_method].freeze
  ADDED_BY = %w[agent ai customer].freeze

  belongs_to :account
  belongs_to :conversation
  belongs_to :contact, optional: true
  belongs_to :inbox, optional: true
  has_many :items, -> { order(:id) }, class_name: 'Catalog::CartItem', dependent: :destroy, inverse_of: :cart
  has_one :order, class_name: 'Catalog::Order', dependent: :nullify, inverse_of: :cart

  validates :status, inclusion: { in: STATUSES }
  validates :source, inclusion: { in: ADDED_BY }
  validates :checkout_step, inclusion: { in: CHECKOUT_STEPS }, allow_nil: true
  validates :payment_method, inclusion: { in: Catalog::OrderPayment::METHODS }, allow_nil: true
  validates :change_for, numericality: { greater_than: 0 }, allow_nil: true

  after_create_commit { Catalog::CartFreightJob.perform_later(contact) if contact }

  def self.open_for(conversation)
    find_by(conversation: conversation, status: 'open')
  end

  def items_total
    items.sum(&:total)
  end

  def freight_value
    freight&.dig('value').to_d
  end

  def total
    items_total + freight_value
  end
end
