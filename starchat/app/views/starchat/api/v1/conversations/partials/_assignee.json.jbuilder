if conversation.ai_assignee.is_a?(Cosmos::Assistant)
  json.assignee do
    json.partial! 'api/v1/models/cosmos/assistant_slim', formats: [:json], resource: conversation.ai_assignee
  end
  json.assignee_type 'Cosmos::Assistant'
end
