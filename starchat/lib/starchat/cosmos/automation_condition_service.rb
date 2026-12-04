module Starchat::Cosmos::AutomationConditionService
  def perform
    super
  rescue CustomExceptions::JevQuotaError
    unmet
  end
end
