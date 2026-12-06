class Api::V1::Accounts::Cosmos::CopilotThreadsController < Api::V1::Accounts::BaseController
  include Cosmos::Copilot::ConversationAccess

  before_action :ensure_message, only: :create
  before_action :ensure_accessible_conversation, only: :create

  def index
    @copilot_threads = Current.account.copilot_threads
                              .where(user_id: Current.user.id, thread_type: requested_thread_type)
                              .includes(:user, :assistant, :conversation)
                              .order(created_at: :desc)
                              .page(permitted_params[:page] || 1)
                              .per(5)
    @copilot_threads = @copilot_threads.where(assistant_id: permitted_params[:assistant_id]) if permitted_params[:assistant_id].present?
  end

  def create
    ActiveRecord::Base.transaction do
      @copilot_thread = Current.account.copilot_threads.create!(
        title: copilot_thread_params[:message].truncate(ApplicationRecord::MAX_STRING_COLUMN_LENGTH, omission: ''),
        user: Current.user,
        assistant: assistant
      )

      copilot_message = @copilot_thread.copilot_messages.create!(
        message_type: :user,
        message: { content: copilot_thread_params[:message] }
      )

      build_copilot_response(copilot_message)
    end
  end

  # Stops what Copilot is working on in the thread. The panel learns of the stop from the agent's message, which the stop
  # marks.
  def stop
    Current.account.copilot_threads.find_by!(id: params[:id], user: Current.user).stop
    head :ok
  end

  private

  def build_copilot_response(copilot_message)
    if Current.account.usage_limits[:cosmos][:responses][:current_available].positive?
      enqueue_copilot_response(copilot_message)
    else
      copilot_message.copilot_thread.copilot_messages.create!(
        message_type: :assistant,
        message: { content: I18n.t('cosmos.copilot_limit'), status: 'failed' }
      )
    end
  end

  def enqueue_copilot_response(copilot_message)
    return enqueue_reply_suggestion if reply_suggestion?

    copilot_message.enqueue_response_job(copilot_thread_params[:conversation_id], Current.user.id)
  end

  def enqueue_reply_suggestion
    Cosmos::Copilot::ReplySuggestionJob.perform_later(
      assistant: @copilot_thread.assistant,
      conversation_id: copilot_thread_params[:conversation_id],
      user_id: Current.user.id,
      copilot_thread_id: @copilot_thread.id
    )
  end

  def ensure_message
    return render_could_not_create_error(I18n.t('cosmos.copilot_message_required')) if copilot_thread_params[:message].blank?
  end

  def ensure_accessible_conversation
    return unless reply_suggestion?

    conversation = accessible_conversation(
      account: Current.account,
      user: Current.user,
      display_id: copilot_thread_params[:conversation_id]
    )
    raise ActiveRecord::RecordNotFound, 'Conversation not found' if conversation.blank?
  end

  def reply_suggestion?
    copilot_thread_params[:request_type] == 'reply_suggestion'
  end

  def assistant
    Current.account.cosmos_assistants.find(copilot_thread_params[:assistant_id])
  end

  def copilot_thread_params
    params.permit(:message, :assistant_id, :conversation_id, :request_type)
  end

  def permitted_params
    params.permit(:page, :thread_type, :assistant_id)
  end

  # The chat history by default; the supervision thread is asked for by its type.
  def requested_thread_type
    CopilotThread.thread_types.key?(permitted_params[:thread_type]) ? permitted_params[:thread_type] : 'chat'
  end
end
