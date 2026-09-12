module Starchat::AsyncDispatcher
  def listeners
    super + [
      CosmosListener.instance,
      Cosmos::ReportingEventListener.instance
    ]
  end
end
