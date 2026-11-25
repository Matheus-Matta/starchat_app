class Api::V1::Accounts::Cosmos::TasksController < Api::V1::Accounts::BaseController
  include Cosmos::Copilot::ConversationAccess

  # These read the conversation itself; rewrite and follow-up only use it as optional context.
  CONVERSATION_REQUIRED_ACTIONS = %w[summarize reply_suggestion product_suggestion label_suggestion].freeze

  before_action :check_authorization
  before_action :ensure_conversation_access

  def rewrite
    return render json: { error: I18n.t('cosmos.invalid_operation') }, status: :unprocessable_content unless Cosmos::RewriteService::ALLOWED_OPERATIONS.include?(params[:operation].to_s.to_sym)

    return render_invalid_input unless valid_text?(params[:content])

    result = Cosmos::RewriteService.new(
      account: Current.account,
      content: params[:content],
      operation: params[:operation],
      conversation_display_id: params[:conversation_display_id]
    ).perform

    render_result(result)
  end

  def summarize
    result = Cosmos::SummaryService.new(
      account: Current.account,
      conversation_display_id: params[:conversation_display_id]
    ).perform

    render_result(result)
  end

  def reply_suggestion
    result = Cosmos::ReplySuggestionService.new(
      account: Current.account,
      conversation_display_id: params[:conversation_display_id],
      user: Current.user
    ).perform

    render_result(result)
  end

  # Offers the catalog product that best fits the conversation; only for accounts that sell from the catalog.
  def product_suggestion
    return render json: { error: I18n.t('errors.catalog.disabled') }, status: :forbidden unless Current.account.feature_enabled?('catalog')

    result = Cosmos::ProductSuggestionService.new(
      account: Current.account,
      conversation_display_id: params[:conversation_display_id]
    ).perform

    render_result(result)
  end

  def label_suggestion
    result = Cosmos::LabelSuggestionService.new(
      account: Current.account,
      conversation_display_id: params[:conversation_display_id]
    ).perform

    render_result(result)
  end

  def follow_up
    context = params[:follow_up_context]
    return render_invalid_input unless context.is_a?(ActionController::Parameters) && valid_text?(params[:message])

    result = Cosmos::FollowUpService.new(
      account: Current.account,
      follow_up_context: context.to_unsafe_h,
      user_message: params[:message],
      conversation_display_id: params[:conversation_display_id]
    ).perform

    render_result(result)
  end

  private

  def valid_text?(value)
    value.is_a?(String) && value.present?
  end

  def render_invalid_input
    render json: { error: I18n.t('cosmos.invalid_task_input') }, status: :unprocessable_content
  end

  def render_result(result)
    if result.nil?
      render json: { message: nil }
    elsif result[:error]
      render json: { error: result[:error] }, status: :unprocessable_content
    else
      response_data = { message: result[:message] }
      response_data[:follow_up_context] = result[:follow_up_context] if result[:follow_up_context]
      render json: response_data
    end
  end

  def check_authorization
    authorize(:'cosmos/tasks')
  end

  # An agent only gets AI help on conversations they can open, as in Copilot.
  def ensure_conversation_access
    display_id = params[:conversation_display_id]
    return if display_id.blank? && CONVERSATION_REQUIRED_ACTIONS.exclude?(action_name)
    return if display_id.present? && accessible_conversation(account: Current.account, user: Current.user, display_id: display_id)

    render json: { error: I18n.t('cosmos.conversation_not_found') }, status: :not_found
  end
end

Api::V1::Accounts::Cosmos::TasksController.prepend_mod_with('Api::V1::Accounts::Cosmos::TasksController')
