module Starchat::Api::V1::Accounts::AssignableAgentsController
  def index
    super
    return unless @include_ai_assignees
    return unless Current.account.feature_enabled?('cosmos_integration')

    assistants = @inboxes.filter_map(&:cosmos_assistant)
    @cosmos_assistants = assistants.uniq if assistants.size == @inboxes.size && assistants.uniq.one?
  end
end
