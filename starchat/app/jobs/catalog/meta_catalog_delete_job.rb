class Catalog::MetaCatalogDeleteJob < ApplicationJob
  queue_as :low

  def perform(account, skus)
    Catalog::MetaCatalogSyncJob.catalog_inboxes(account).each do |inbox|
      Catalog::MetaCatalogSyncService.new(inbox: inbox).delete(skus)
    end
  end
end
