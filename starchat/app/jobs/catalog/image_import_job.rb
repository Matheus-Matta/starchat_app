# Downloads catalog photos given by link (API, bulk upsert and spreadsheet import): the photos
# of a product, or the one of a variant. Each link is downloaded once: the photo keeps it as
# its source_url, so sending the same links again changes nothing.
class Catalog::ImageImportJob < ApplicationJob
  queue_as :low

  MAX_DOWNLOAD_SIZE = 10.megabytes
  ALLOWED_CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze

  def perform(record, urls)
    record.is_a?(Catalog::Variant) ? import_variant_image(record, urls.first) : import_product_images(record, urls)
  end

  private

  def import_product_images(product, urls)
    imported_urls = product.images.blobs.filter_map { |blob| blob.metadata['source_url'] }
    (urls.compact_blank.uniq - imported_urls).each { |url| download(product, url) { |file| product.images.attach(**file) } }
  end

  # The variant has one photo: a new link replaces it.
  def import_variant_image(variant, url)
    return if variant.image.attached? && variant.image.blob.metadata['source_url'] == url

    download(variant, url) { |file| variant.image.attach(**file) }
  end

  def download(record, url)
    SafeFetch.fetch(url, max_bytes: MAX_DOWNLOAD_SIZE, allowed_content_type_prefixes: [], allowed_content_types: ALLOWED_CONTENT_TYPES) do |file|
      yield({ io: file.tempfile, filename: file.original_filename, content_type: file.content_type, metadata: { source_url: url } })
    end
  rescue SafeFetch::Error => e
    Rails.logger.warn "[Catalog] #{record.class.name}=#{record.id} could not import image #{url}: #{e.class} - #{e.message}"
  end
end
