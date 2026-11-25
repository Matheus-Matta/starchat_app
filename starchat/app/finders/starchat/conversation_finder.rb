module Starchat::ConversationFinder
  # The conversations Cosmos is attending: the pending ones, whatever status the list filters by.
  COSMOS_TYPE = 'cosmos'.freeze

  def conversations_base_query
    return super unless current_account.feature_enabled?('sla')

    super.includes(:applied_sla, :sla_events, inbox: :working_hours)
  end

  private

  def filter_by_status
    return super unless params[:conversation_type] == COSMOS_TYPE

    @conversations = @conversations.pending
  end
end
