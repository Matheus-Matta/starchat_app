class Api::V1::Accounts::Catalog::BaseController < Api::V1::Accounts::StarchatAccountsController
  include ::Catalog::FeatureCheck

  # Agents browse the catalog to sell; only administrators change it.
  READ_ACTIONS = %w[index show suggestions quote].freeze

  before_action :check_admin_authorization?, unless: -> { READ_ACTIONS.include?(action_name) }

  private

  def render_record_errors(record)
    render json: { message: record.errors.full_messages.join(', ') }, status: :unprocessable_entity
  end
end
