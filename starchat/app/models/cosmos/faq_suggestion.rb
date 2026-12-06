# == Schema Information
#
# Table name: cosmos_faq_suggestions
#
#  id           :bigint           not null, primary key
#  answer       :text             not null
#  embedding    :vector(1536)
#  language     :string           default("en"), not null
#  question     :string           not null
#  source_count :integer          default(0), not null
#  status       :integer          default("open"), not null
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  account_id   :bigint           not null
#  assistant_id :bigint           not null
#
# Indexes
#
#  idx_cap_faq_suggestions_on_account_assistant_status_language  (account_id,assistant_id,status,language)
#  index_cosmos_faq_suggestions_on_account_id                    (account_id)
#  index_cosmos_faq_suggestions_on_assistant_id                  (assistant_id)
#  vector_idx_cosmos_faq_suggestions_embedding                   (embedding) USING ivfflat
#
class Cosmos::FaqSuggestion < ApplicationRecord
  self.table_name = 'cosmos_faq_suggestions'

  belongs_to :assistant, class_name: 'Cosmos::Assistant'
  belongs_to :account
  has_many :observations,
           class_name: 'Cosmos::FaqObservation',
           dependent: :delete_all,
           inverse_of: :faq_suggestion
  has_neighbors :embedding, normalize: true

  enum :status, { open: 0, approved: 1, dismissed: 2 }

  validates :question, :answer, :language, presence: true

  before_validation :ensure_account
  after_commit :update_embedding, on: [:create, :update]

  scope :ordered, -> { order(source_count: :desc, updated_at: :desc) }
  scope :by_language, ->(language) { where(language: language) }

  def embedding_text
    "#{question}: #{answer}"
  end

  private

  def ensure_account
    self.account = assistant&.account
  end

  def update_embedding
    return unless open?
    return unless saved_change_to_question? || saved_change_to_answer? || embedding.nil?
    return if previously_new_record? && embedding.present?

    Cosmos::Llm::UpdateEmbeddingJob.perform_later(self)
  end
end
