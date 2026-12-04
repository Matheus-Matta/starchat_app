module Starchat::TriggerScheduledItemsJob
  def perform
    super
    Sla::TriggerSlasForAccountsJob.perform_later

    # Continues Copilot runs whose next job was lost
    Cosmos::Copilot::RecoverRunsJob.perform_later
  end
end
