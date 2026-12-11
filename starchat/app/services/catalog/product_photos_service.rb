# Sends the photos of a product to the customer: the variant's own photo first, then the
# product's, at most MAX_PHOTOS. Each photo goes in its own message, as WhatsApp carries one
# media per message; sent in a row without captions, WhatsApp shows them as one album. With
# except_display_image the photo already on the product card is left out. The files are
# copied, so deleting a message never removes the photo from the catalog. Returns the
# messages, none without photos.
class Catalog::ProductPhotosService
  MAX_PHOTOS = 4

  pattr_initialize [:conversation!, :variant!, :sender!, { except_display_image: false }]

  def perform
    photos.map do |photo|
      message = conversation.messages.new(
        message_type: :outgoing, account_id: conversation.account_id, inbox_id: conversation.inbox_id, sender: sender,
        content_attributes: { catalog_generated: true }
      )
      message.attachments.new(
        account_id: conversation.account_id, file_type: :image,
        file: { io: StringIO.new(photo.download), filename: photo.filename.to_s, content_type: photo.content_type }
      )
      message.save!
      message
    end
  end

  private

  def photos
    photos = [(variant.image if variant.image.attached?), *variant.product.images].compact.uniq(&:blob_id)
    photos.reject! { |photo| photo.blob_id == variant.display_image&.blob_id } if except_display_image
    photos.first(MAX_PHOTOS)
  end
end
