module Starchat::SyncDispatcher
  def listeners
    super + [
      Cosmos::ConversationOutcomeEventListener.instance
    ]
  end
end
