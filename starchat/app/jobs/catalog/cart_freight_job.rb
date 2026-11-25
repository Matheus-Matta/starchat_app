# Quotes the freight again for the open carts of a contact: their address changed, or a
# cart was just opened. Quoting calls the CEP and route APIs, so it runs in the background.
class Catalog::CartFreightJob < ApplicationJob
  queue_as :default

  def perform(contact)
    Catalog::Cart.where(contact: contact, status: 'open').find_each do |cart|
      Catalog::CartDeliveryService.new(cart: cart).refresh
    end
  end
end
