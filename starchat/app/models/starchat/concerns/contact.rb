module Starchat::Concerns::Contact
  extend ActiveSupport::Concern
  included do
    has_many :campaign_recipients, dependent: :destroy_async
    has_one :catalog_customer_profile, class_name: 'Catalog::CustomerProfile', dependent: :delete
    has_many :catalog_addresses, -> { ordered }, class_name: 'Catalog::CustomerAddress', dependent: :delete_all, inverse_of: :contact
    # A sale stays when the contact goes; it keeps the customer's name and document.
    has_many :catalog_orders, class_name: 'Catalog::Order', dependent: :nullify

    # The contacts of the given conversations or messages, such as the records in a Copilot saved set.
    scope :of_conversations, ->(conversation_ids) { where(id: Conversation.where(id: conversation_ids).select(:contact_id)) }
    scope :of_messages, ->(message_ids) { of_conversations(Message.where(id: message_ids).select(:conversation_id)) }
  end
end
