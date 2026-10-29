class Api::V1::Accounts::Catalog::WhatsappInboxesController < Api::V1::Accounts::Catalog::BaseController
  before_action :fetch_inbox, only: [:update, :sync]

  def index
    @inboxes = Current.account.inboxes.where(channel_type: 'Channel::Whatsapp').includes(:channel)
                      .select { |inbox| inbox.channel.provider == 'whatsapp_cloud' }
  end

  def update
    channel = @inbox.channel
    channel.provider_config = channel.provider_config.merge(
      'catalog_id' => params.require(:catalog_id).to_s.strip.presence,
      'catalog_product_url' => params[:catalog_product_url].to_s.strip.presence
    )
    # Saved without validation: provider config validation calls Meta to check the credentials.
    channel.save!(validate: false)
    Catalog::MetaCatalogSyncJob.perform_later(Current.account, @inbox) if Catalog.whatsapp_catalog_id(@inbox)
  end

  def sync
    Catalog::MetaCatalogSyncJob.perform_later(Current.account, @inbox)
    head :accepted
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.where(channel_type: 'Channel::Whatsapp').find(params[:id])
  end
end
