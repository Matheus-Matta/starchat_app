module Starchat::Conversations::AssignmentService
  def perform
    return super unless assignee_type.to_s == 'Cosmos::Assistant'
    return unless conversation.account.feature_enabled?('cosmos_integration')

    assign_ai_assignee(cosmos_assistant)
  end

  private

  def open_on_assignment?
    super || conversation.ai_assignee_type == 'Cosmos::Assistant'
  end

  def cosmos_assistant
    assistant = conversation.inbox.cosmos_assistant
    assistant if assistant&.id == assignee_id.to_i
  end
end
