class Catalog::MetaCatalogDeleteJob < ApplicationJob
  queue_as :low

  def perform(account, skus)
    obsolete_skus = skus - account.catalog_variants.where(sku: skus).pluck(:sku)
    return if obsolete_skus.empty?

    Catalog::MetaCatalogSyncJob.catalog_inboxes(account).each do |inbox|
      Catalog::MetaCatalogSyncService.new(inbox: inbox).delete(obsolete_skus)
    end
  end
end
