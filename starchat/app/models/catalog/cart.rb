# What a customer is putting together in a conversation. Each conversation has at most
# one open cart; there is no checkout yet, so a cart is simply closed when done.
# == Schema Information
#
# Table name: catalog_carts
#
#  id                  :bigint           not null, primary key
#  customer_ordered_at :datetime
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
  ADDED_BY = %w[agent ai customer].freeze

  belongs_to :account
  belongs_to :conversation
  belongs_to :contact, optional: true
  belongs_to :inbox, optional: true
  has_many :items, -> { order(:id) }, class_name: 'Catalog::CartItem', dependent: :destroy, inverse_of: :cart

  validates :status, inclusion: { in: STATUSES }
  validates :source, inclusion: { in: ADDED_BY }

  def self.open_for(conversation)
    find_by(conversation: conversation, status: 'open')
  end

  def total
    items.sum(&:total)
  end
end
