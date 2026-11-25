module Starchat::AsyncDispatcher
  def listeners
    super + [
      CosmosListener.instance,
      Cosmos::ReportingEventListener.instance,
      Cosmos::ConversationOutcomeEventListener.instance,
      Cosmos::SupervisionListener.instance
    ]
  end
end
