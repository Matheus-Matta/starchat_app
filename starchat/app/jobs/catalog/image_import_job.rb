class Catalog::ImageImportJob < ApplicationJob
  queue_as :low

  MAX_DOWNLOAD_SIZE = 10.megabytes
  ALLOWED_CONTENT_TYPES = %w[image/jpeg image/png image/webp].freeze

  def perform(product, urls)
    imported_urls = product.images.blobs.filter_map { |blob| blob.metadata['source_url'] }

    (urls.compact_blank.uniq - imported_urls).each do |url|
      SafeFetch.fetch(url, max_bytes: MAX_DOWNLOAD_SIZE, allowed_content_type_prefixes: [], allowed_content_types: ALLOWED_CONTENT_TYPES) do |file|
        product.images.attach(io: file.tempfile, filename: file.original_filename, content_type: file.content_type,
                              metadata: { source_url: url })
      end
    rescue SafeFetch::Error => e
      Rails.logger.warn "[Catalog] product=#{product.id} could not import image #{url}: #{e.class} - #{e.message}"
    end
  end
end
