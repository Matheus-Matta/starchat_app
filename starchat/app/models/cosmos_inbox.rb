# == Schema Information
#
# Table name: cosmos_inboxes
#
#  id                  :bigint           not null, primary key
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  cosmos_assistant_id :bigint           not null
#  inbox_id            :bigint           not null
#
# Indexes
#
#  index_cosmos_inboxes_on_cosmos_assistant_id               (cosmos_assistant_id)
#  index_cosmos_inboxes_on_cosmos_assistant_id_and_inbox_id  (cosmos_assistant_id,inbox_id) UNIQUE
#  index_cosmos_inboxes_on_inbox_id                          (inbox_id) UNIQUE
#
class CosmosInbox < ApplicationRecord
  belongs_to :cosmos_assistant, class_name: 'Cosmos::Assistant'
  belongs_to :inbox

  validates :inbox_id, uniqueness: true
  validate :ensure_exclusive_bot_provider

  private

  def ensure_exclusive_bot_provider
    provider = inbox&.conflicting_bot_provider(:cosmos)
    errors.add(:base, I18n.t('errors.inboxes.bot_provider_conflict', current_provider: provider, requested_provider: 'Cosmos')) if provider
  end
end
