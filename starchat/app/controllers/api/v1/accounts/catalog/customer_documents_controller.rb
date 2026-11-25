# Fills, in the background, the CPF or CNPJ of contacts and orders that came without one.
class Api::V1::Accounts::Catalog::CustomerDocumentsController < Api::V1::Accounts::Catalog::BaseController
  def backfill
    Catalog::DocumentBackfillJob.perform_later(Current.account)
    head :accepted
  end
end
