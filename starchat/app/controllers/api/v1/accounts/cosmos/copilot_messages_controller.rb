class Api::V1::Accounts::Cosmos::CopilotMessagesController < Api::V1::Accounts::BaseController
  before_action :set_copilot_thread

  # The newest page, oldest first: a supervision thread keeps every alert and grows for good.
  def index
    @copilot_messages_page = @copilot_thread
                             .copilot_messages
                             .includes(:copilot_thread)
                             .order(created_at: :desc, id: :desc)
                             .page(permitted_params[:page] || 1)
                             .per(1000)
    @copilot_messages = @copilot_messages_page.reverse
  end

  # Copilot answers one message at a time, so a message sent while it works is refused instead of waiting in line.
  def create
    return render_could_not_create_error(I18n.t('cosmos.copilot.still_working')) if @copilot_thread.working?

    @copilot_message = @copilot_thread.copilot_messages.create!(
      message: { content: params[:message] },
      message_type: :user
    )
    if Current.account.usage_limits[:cosmos][:responses][:current_available].positive?
      @copilot_message.enqueue_response_job(params[:conversation_id], Current.user.id)
    else
      @copilot_thread.copilot_messages.create!(message_type: :assistant, message: { content: I18n.t('cosmos.copilot_limit') })
    end
  end

  private

  def set_copilot_thread
    @copilot_thread = Current.account.copilot_threads.find_by!(
      id: params[:copilot_thread_id],
      user: Current.user
    )
  end

  def permitted_params
    params.permit(:page)
  end
end
