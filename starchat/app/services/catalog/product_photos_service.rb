# Sends the photos of a product to the customer: the variant's own photo first, then the
# product's, at most MAX_PHOTOS. A variant of a product with options that has its own photo
# sends only that one, as the product's photos may show another color or finish; with
# main_only, only the product's main photo goes. Each photo goes in its own message, as
# WhatsApp carries one media per message; sent in a row without captions, WhatsApp shows
# them as one album. With except_display_image the photo already on the product card is
# left out. The files are copied, so deleting a message never removes the photo from the
# catalog. With skip_external_send the messages are saved for the caller to send. Returns
# the messages, none without photos.
class Catalog::ProductPhotosService
  MAX_PHOTOS = 4

  pattr_initialize [:conversation!, :variant!, :sender!, { except_display_image: false, main_only: false, skip_external_send: false }]

  def perform
    photos.map do |photo|
      message = conversation.messages.new(
        message_type: :outgoing, account_id: conversation.account_id, inbox_id: conversation.inbox_id, sender: sender,
        content_attributes: { catalog_generated: true }, skip_external_send: skip_external_send
      )
      message.attachments.new(
        account_id: conversation.account_id, file_type: :image,
        file: { io: StringIO.new(photo.download), filename: photo.filename.to_s, content_type: photo.content_type }
      )
      message.save!
      message
    end
  end

  def photos
    photos = if main_only
               [variant.product.images.first || variant.display_image]
             elsif variant.product.product_type == 'variable' && variant.image.attached?
               [variant.image]
             else
               [(variant.image if variant.image.attached?), *variant.product.images]
             end.compact.uniq(&:blob_id)
    photos.reject! { |photo| photo.blob_id == variant.display_image&.blob_id } if except_display_image
    photos.first(MAX_PHOTOS)
  end
end
