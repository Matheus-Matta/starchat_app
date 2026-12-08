# Sends the photos of a product to the customer: the variant's own photo first, then the
# product's, at most MAX_PHOTOS in one message. Without a caption WhatsApp shows them as one
# album instead of repeating the name under each photo. With except_display_image the photo
# already on the product card is left out. The files are copied, so deleting the message never
# removes the photo from the catalog. Returns nil without photos.
class Catalog::ProductPhotosService
  MAX_PHOTOS = 2

  pattr_initialize [:conversation!, :variant!, :sender!, { except_display_image: false }]

  def perform
    return if photos.empty?

    message = conversation.messages.new(
      message_type: :outgoing, account_id: conversation.account_id, inbox_id: conversation.inbox_id, sender: sender,
      content_attributes: { catalog_generated: true }
    )
    photos.each do |photo|
      message.attachments.new(
        account_id: conversation.account_id, file_type: :image,
        file: { io: StringIO.new(photo.download), filename: photo.filename.to_s, content_type: photo.content_type }
      )
    end
    message.save!
    message
  end

  private

  def photos
    @photos ||= begin
      photos = [(variant.image if variant.image.attached?), *variant.product.images].compact.uniq(&:blob_id)
      photos.reject! { |photo| photo.blob_id == variant.display_image&.blob_id } if except_display_image
      photos.first(MAX_PHOTOS)
    end
  end
end
