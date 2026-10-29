class Api::V1::Accounts::Catalog::BaseController < Api::V1::Accounts::StarchatAccountsController
  # Agents browse the catalog to sell; only administrators change it.
  READ_ACTIONS = %w[index show suggestions].freeze

  before_action :ensure_catalog_enabled!
  before_action :check_admin_authorization?, unless: -> { READ_ACTIONS.include?(action_name) }

  private

  def ensure_catalog_enabled!
    return if Current.account.feature_enabled?('catalog')

    render json: { error: I18n.t('errors.catalog.disabled') }, status: :forbidden
  end

  def render_destroy_errors(record)
    render json: { message: record.errors.full_messages.join(', ') }, status: :unprocessable_entity
  end
end
