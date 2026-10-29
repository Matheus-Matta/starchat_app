module Starchat::Audit::Account
  extend ActiveSupport::Concern

  included do
    audited except: [:updated_at, :cosmos_api_key], on: [:update]
    has_associated_audits
  end
end
