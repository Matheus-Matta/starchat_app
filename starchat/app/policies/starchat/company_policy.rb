module Starchat::CompanyPolicy
  def enrich?
    @account_user.administrator?
  end
end
