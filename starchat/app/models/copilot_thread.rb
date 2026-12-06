# == Schema Information
#
# Table name: copilot_threads
#
#  id              :bigint           not null, primary key
#  thread_type     :integer          default("chat"), not null
#  title           :string           not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  assistant_id    :integer
#  conversation_id :bigint
#  user_id         :bigint           not null
#
# Indexes
#
#  idx_on_user_id_assistant_id_thread_type_db260c667c  (user_id,assistant_id,thread_type)
#  index_copilot_threads_on_account_id                 (account_id)
#  index_copilot_threads_on_assistant_id               (assistant_id)
#  index_copilot_threads_on_user_id                    (user_id)
#
class CopilotThread < ApplicationRecord
  HISTORY_LIMIT = 50

  belongs_to :user
  belongs_to :account
  belongs_to :assistant, class_name: 'Cosmos::Assistant'
  # The conversation an automatic reply suggestion was written for.
  belongs_to :conversation, optional: true
  has_many :copilot_messages, dependent: :destroy_async
  has_many :copilot_runs, dependent: :destroy_async

  # chat: the user talks to Copilot. supervision: Cosmos warns an admin about agent messages
  # that broke the supervision rules. reply_suggestion: an automatic reply drafted for the assignee.
  enum :thread_type, { chat: 0, supervision: 1, reply_suggestion: 2 }, prefix: :type

  validates :title, presence: true

  def push_event_data
    {
      id: id,
      title: title,
      thread_type: thread_type,
      conversation_id: conversation&.display_id,
      created_at: created_at.to_i,
      user: user.push_event_data,
      account_id: account_id
    }
  end

  # A turn waiting on a change the agent has not approved does not count, because the agent's next message rejects it.
  def working?
    CopilotRun::Turn.unfinished.exists?(copilot_thread: self) && !CopilotRun::Action.awaiting_approval.exists?(copilot_thread: self)
  end

  # A reply suggestion, or a message the old Copilot never answered, has no turn to stop, so it is marked stopped instead,
  # and the panel lets the agent write again. A reply suggestion checks the mark under the same lock before it is saved.
  def stop
    turns = CopilotRun::Turn.unfinished.where(copilot_thread: self)
    return turns.find_each(&:stop) if turns.exists?

    with_lock do
      request = copilot_messages.user.order(:id).last
      request.update!(message: request.message.merge('status' => 'stopped')) unless request.copilot_run
    end
  end

  # A collection or review saved in this thread, which a Copilot tool call can read from.
  def saved_set(id, types: [CopilotRun::Collection, CopilotRun::Review])
    copilot_runs.where(account: account, user: user, type: types.map(&:sti_name)).find(id)
  end

  # The latest messages only: a supervision thread keeps every alert and grows for good.
  def previous_history
    copilot_messages
      .where(message_type: %w[user assistant])
      .order(created_at: :desc)
      .limit(HISTORY_LIMIT)
      .reverse
      .map do |copilot_message|
        {
          content: copilot_message.message['content'],
          role: copilot_message.message_type
        }
      end
  end
end
