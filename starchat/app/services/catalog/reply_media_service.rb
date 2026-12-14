# Sends what the catalog tools showed during a Cosmos reply: photos and product cards. The
# tools only stage them (Cosmos::Tools::CatalogBaseTool#stage_media), so they go out with the
# reply's text and buttons once it is written. The messages are saved without being sent and
# returned in order, for Cosmos::Conversation::MessageBuilder to send them with the text.
class Catalog::ReplyMediaService
  pattr_initialize [:conversation!, :sender!, :media!]

  def perform
    media.flat_map do |entry|
      variants = conversation.account.catalog_variants.includes(:product).where(id: entry['variant_ids']).index_by(&:id)
                             .values_at(*entry['variant_ids']).compact
      next [] if variants.empty?

      case entry['kind']
      when 'photos' then photos(variants.first, with_card: entry['with_card'])
      when 'main_photo' then Catalog::ProductPhotosService.new(**options, variant: variants.first, main_only: true).perform
      when 'products' then cards(variants, entry['text'])
      end
    end
  end

  private

  def options
    { conversation: conversation, sender: sender, skip_external_send: true }
  end

  # The product card closes the photos with its own photo and the Add button, so the other photos go before it.
  def photos(variant, with_card:)
    messages = Catalog::ProductPhotosService.new(**options, variant: variant, except_display_image: with_card).perform
    with_card ? messages + cards([variant], nil) : messages
  end

  def cards(variants, text)
    service = Catalog::ProductMessageService.new(**options, variants: variants, text: text)
    service.perform
    service.messages
  end
end
