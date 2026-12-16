class Api::V1::Accounts::Cosmos::AssistantsController < Api::V1::Accounts::BaseController
  before_action -> { check_authorization(Cosmos::Assistant) }

  before_action :set_assistant, only: [:show, :update, :destroy, :avatar, :playground, :metrics, :faq_stats, :summary, :drilldown]

  def index
    @assistants = account_assistants.ordered.with_attached_avatar
  end

  def show; end

  def create
    @assistant = account_assistants.create!(assistant_params)
  end

  def update
    @assistant.with_lock do
      permitted_params = assistant_params
      permitted_params[:config] = @assistant.config.merge(permitted_params[:config].to_h) if permitted_params[:config]

      @assistant.update!(permitted_params)
    end
  end

  def avatar
    @assistant.avatar.purge
    render :show
  end

  def destroy
    @assistant.destroy
    head :no_content
  end

  def playground
    response = if Current.account.feature_enabled?('cosmos_integration_v2')
                 Cosmos::Assistant::AgentRunnerService.new(
                   assistant: @assistant,
                   run_options: Cosmos::Assistant::AgentRunnerService::RunOptions.new(source: 'playground')
                 ).generate_response(message_history: agent_runner_message_history)
               else
                 Cosmos::Llm::AssistantChatService.new(assistant: @assistant).generate_response(
                   additional_message: playground_params[:message_content],
                   message_history: message_history
                 )
               end

    render json: response
  rescue StandardError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def tools
    assistant = Cosmos::Assistant.new(account: Current.account)
    @tools = assistant.available_agent_tools
  end

  def metrics
    render json: Cosmos::AssistantStatsBuilder.new(@assistant, params[:range], params[:timezone_offset]).metrics
  end

  def faq_stats
    builder = Cosmos::AssistantStatsBuilder.new(
      @assistant,
      suggestions_scope: Cosmos::FaqSuggestionFinder.new(Current.user, Current.account).perform
    )

    render json: builder.faq_stats
  end

  def summary
    window = Cosmos::AssistantStatsWindow.new(params[:range], params[:timezone_offset])
    result = cached_or_generated_summary(window, summary_stats)

    if result[:error]
      render json: { error: result[:error] }, status: :unprocessable_content
    else
      render json: { message: result[:message] }
    end
  end

  def drilldown
    return head :unprocessable_entity unless Cosmos::AssistantDrilldownBuilder.supported_metric?(params[:metric])

    render json: Cosmos::AssistantDrilldownBuilder.new(@assistant, drilldown_params).build
  end

  private

  def drilldown_params
    params.permit(:metric, :range, :timezone_offset, :page, :per_page)
  end

  def cached_or_generated_summary(window, stats)
    cache_key = summary_cache_key(window)
    cached = Rails.cache.read(cache_key)
    return cached if cached

    result = Cosmos::OverviewSummaryService.new(
      account: Current.account,
      assistant: @assistant,
      first_name: Current.user.name.to_s.split.first,
      stats: stats,
      period: window.period
    ).perform
    # Don't cache transient LLM/config failures, otherwise every reload returns 422 for the next hour.
    Rails.cache.write(cache_key, result, expires_in: 1.hour) unless result[:error]
    result
  end

  def summary_stats
    params.require(:stats).permit(
      conversations_handled: %i[current],
      hours_saved: %i[current],
      auto_resolution_rate: %i[current trend],
      handoff_rate: %i[current trend],
      reopen_rate: %i[current trend],
      knowledge: %i[coverage approved documents]
    ).to_h.deep_symbolize_keys
  end

  def summary_cache_key(window)
    "cosmos_overview_summary/#{@assistant.id}/#{Current.user.id}/#{window.range}/#{window.timezone}/#{Date.current}"
  end

  def set_assistant
    @assistant = account_assistants.find(params[:id])
  end

  def account_assistants
    @account_assistants ||= Cosmos::Assistant.for_account(Current.account.id)
  end

  def assistant_params
    config_attributes = [
      :product_name, :feature_faq, :feature_memory, :feature_citation,
      :welcome_message, :handoff_message, :resolution_message,
      :instructions, :temperature, :auto_resolve_mode, :response_window,
      :feature_supervision, :feature_auto_reply_suggestion,
      *Cosmos::Assistant::SUPERVISION_OPTIONS.map(&:to_sym)
    ]
    if Current.account.feature_enabled?('cosmos_integration_v2')
      config_attributes += [:auto_resolve_after, :send_inactivity_resolution_message, :follow_up_enabled, :follow_up_after, :follow_up_limit]
      config_attributes << :feature_catalog_sales if Current.account.feature_enabled?('catalog')
    end

    permitted = params.require(:assistant).permit(
      :name, :description, :avatar,
      config: config_attributes,
      response_guidelines: [],
      guardrails: [],
      supervision_rules: []
    )

    permit_audience_config(permitted)

    permitted
  end

  # The audience is a recursive condition tree that strong params can't whitelist by shape;
  # pass it through raw and let Cosmos::AudienceValidator enforce validity.
  def permit_audience_config(permitted)
    config = params[:assistant][:config]
    return unless config.try(:key?, :audience)

    audience = config[:audience]
    permitted[:config][:audience] = audience.respond_to?(:permit!) ? audience.permit!.to_h : audience
  end

  def playground_params
    params.require(:assistant).permit(:message_content, message_history: [:role, :content, :agent_name])
  end

  def message_history
    (playground_params[:message_history] || []).map do |message|
      msg = { role: message[:role], content: message[:content] }
      msg[:agent_name] = message[:agent_name] if message[:agent_name].present?
      msg
    end
  end

  def agent_runner_message_history
    history = message_history
    user_message = { role: 'user', content: playground_params[:message_content] }
    return history if history.last == user_message

    history + [user_message]
  end
end
