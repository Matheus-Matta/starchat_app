# == Schema Information
#
# Table name: cosmos_assistant_responses
#
#  id                :bigint           not null, primary key
#  answer            :text             not null
#  documentable_type :string
#  edited            :boolean          default(FALSE), not null
#  embedding         :vector(1536)
#  question          :string           not null
#  status            :integer          default("approved"), not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  account_id        :bigint           not null
#  assistant_id      :bigint           not null
#  documentable_id   :bigint
#
# Indexes
#
#  idx_cap_asst_resp_on_documentable                 (documentable_id,documentable_type)
#  index_cosmos_assistant_responses_on_account_id    (account_id)
#  index_cosmos_assistant_responses_on_assistant_id  (assistant_id)
#  index_cosmos_assistant_responses_on_status        (status)
#  vector_idx_knowledge_entries_embedding            (embedding) USING ivfflat
#
class Cosmos::AssistantResponse < ApplicationRecord
  self.table_name = 'cosmos_assistant_responses'

  belongs_to :assistant, class_name: 'Cosmos::Assistant'
  belongs_to :account
  belongs_to :documentable, polymorphic: true, optional: true
  has_neighbors :embedding, normalize: true

  validates :question, presence: true
  validates :answer, presence: true
  validate :assistant_belongs_to_account

  before_validation :ensure_account
  before_validation :ensure_status
  after_commit :update_response_embedding, on: [:create, :update]

  scope :ordered, -> { order(created_at: :desc) }
  scope :by_account, ->(account_id) { where(account_id: account_id) }
  scope :by_assistant, ->(assistant_id) { where(assistant_id: assistant_id) }

  enum :status, { approved: 1 }

  # Cosine distance beyond which an FAQ no longer relates to the query, the cutoff catalog search uses too.
  # Without it the nearest FAQs come back even when none is about the question, and the model answers from them.
  MAX_SEARCH_DISTANCE = 0.7
  SEARCH_LIMIT = 5

  def self.search(query, account:)
    embedding = Cosmos::Llm::EmbeddingService.new(account: account).get_embedding(query)
    return none if embedding.blank?

    distance = sanitize_sql_array(["(#{table_name}.embedding <=> ?::vector)", "[#{embedding.join(',')}]"])
    nearest_neighbors(:embedding, embedding, distance: 'cosine').where("#{distance} < ?", MAX_SEARCH_DISTANCE).limit(SEARCH_LIMIT)
  end

  def customer_visible_source_url
    documentable.customer_visible_source_url if documentable.is_a?(Cosmos::Document)
  end

  def embedding_text
    "#{question}: #{answer}"
  end

  private

  def ensure_status
    self.status ||= :approved
  end

  def ensure_account
    self.account ||= assistant&.account
  end

  def assistant_belongs_to_account
    return if assistant.blank? || assistant.account_id == account_id

    errors.add(:assistant, :invalid)
  end

  def update_response_embedding
    return if previously_new_record? && embedding.present?
    return unless saved_change_to_question? || saved_change_to_answer? || embedding.nil?

    Cosmos::Llm::UpdateEmbeddingJob.perform_later(self)
  end
end
