# Every catalog endpoint answers only while the account has the catalog module.
module Catalog::FeatureCheck
  extend ActiveSupport::Concern

  included do
    before_action :ensure_catalog_enabled!
  end

  private

  def ensure_catalog_enabled!
    return if Current.account.feature_enabled?('catalog')

    render json: { error: I18n.t('errors.catalog.disabled') }, status: :forbidden
  end
end
