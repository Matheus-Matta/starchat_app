# One row per LLM API response, kept per account so AI usage can be billed whichever
# key paid the provider.
# == Schema Information
#
# Table name: llm_usage_records
#
#  id                :bigint           not null, primary key
#  cached_tokens     :integer          default(0), not null
#  credential_source :string           not null
#  feature           :string           not null
#  input_tokens      :integer          default(0), not null
#  model             :string           not null
#  output_tokens     :integer          default(0), not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  account_id        :bigint           not null
#
# Indexes
#
#  index_llm_usage_records_on_account_id_and_created_at  (account_id,created_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id)
#
class LlmUsageRecord < ApplicationRecord
  CREDENTIAL_SOURCES = %w[system account hook].freeze

  belongs_to :account

  validates :feature, :model, presence: true
  validates :credential_source, inclusion: { in: CREDENTIAL_SOURCES }
end
