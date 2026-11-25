class Api::V1::Accounts::Catalog::WhatsappInboxesController < Api::V1::Accounts::Catalog::BaseController
  before_action :fetch_inbox, only: [:update, :sync]

  def index
    @inboxes = Current.account.inboxes.where(channel_type: 'Channel::Whatsapp').includes(:channel)
                      .select { |inbox| inbox.channel.provider == 'whatsapp_cloud' }
  end

  # Turning the catalog on creates or connects the Meta catalog and sends the products to it.
  def update
    setup = Catalog::MetaCatalogSetupService.new(inbox: @inbox)
    if params.key?(:enabled)
      ActiveModel::Type::Boolean.new.cast(params[:enabled]) ? setup.perform : setup.disconnect
    end
    save_product_url if params.key?(:catalog_product_url)
  rescue Catalog::MetaCatalogSyncService::Error => e
    render json: { message: I18n.t('catalog.whatsapp.setup_failed', error: e.message) }, status: :unprocessable_entity
  end

  def sync
    Catalog::MetaCatalogSyncJob.perform_later(Current.account, @inbox)
    head :accepted
  end

  private

  def save_product_url
    channel = @inbox.channel
    channel.provider_config = channel.provider_config.merge('catalog_product_url' => params[:catalog_product_url].to_s.strip.presence)
    # Saved without validation: provider config validation calls Meta to check the credentials.
    channel.save!(validate: false)
  end

  def fetch_inbox
    @inbox = Current.account.inboxes.where(channel_type: 'Channel::Whatsapp').find(params[:id])
  end
end
