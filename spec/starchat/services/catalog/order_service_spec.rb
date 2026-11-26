require 'rails_helper'

RSpec.describe Catalog::OrderService do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account) }
  let(:chair) { account.catalog_products.create!(name: 'Chair', variants_attributes: [{ sku: 'CHAIR', price: 100, stock_quantity: 10 }]) }
  let(:pair) do
    account.catalog_products.create!(name: 'Chair pair', product_type: 'kit', variants_attributes: [{ sku: 'PAIR', price: 180 }],
                                     kit_components_attributes: [{ variant_id: chair.default_variant.id, quantity: 2 }])
  end
  let(:delivery_address) { nil }
  let(:order) do
    cart_service = Catalog::CartService.new(conversation: conversation, added_by: 'agent')
    cart_service.add_item(variant: chair.default_variant, quantity: 3)
    cart_service.add_item(variant: pair.default_variant)
    cart_service.cart.update!(delivery_address: delivery_address, freight: delivery_address && { 'name' => 'Carrier', 'value' => '20' })
    Catalog::OrderCreationService.new(cart: cart_service.cart, source: 'agent', user: agent).perform
  end
  let(:service) { described_class.new(order: order, user: agent) }

  it 'takes the stock on confirmation, kits from their components, and gives it back on cancellation' do
    service.confirm
    expect(chair.default_variant.reload.stock_quantity).to eq(5)
    expect(order).to have_attributes(status: 'confirmed', overall_status: 'awaiting_picking')

    service.cancel('Customer gave up')

    expect(chair.default_variant.reload.stock_quantity).to eq(10)
    expect(order).to have_attributes(status: 'cancelled', overall_status: 'cancelled', payment_status: 'cancelled',
                                     cancel_reason: 'Customer gave up')
    expect(order.history.pluck('event')).to eq(%w[created confirmed cancelled])
  end

  it 'restores the original component stock when the kit changes after confirmation' do
    service.confirm
    replacement = account.catalog_products.create!(
      name: 'New chair', variants_attributes: [{ sku: 'NEW-CHAIR', price: 100, stock_quantity: 20 }]
    ).default_variant
    pair.kit_components.sole.update!(variant: replacement, quantity: 4)

    service.cancel(nil)

    expect(chair.default_variant.reload.stock_quantity).to eq(10)
    expect(replacement.reload.stock_quantity).to eq(20)
  end

  it 'does not restore stock for products that only started tracking stock after confirmation' do
    order
    chair.update!(track_stock: false)
    pair.update!(track_stock: false)
    service.confirm
    chair.update!(track_stock: true)
    pair.update!(track_stock: true)

    service.cancel(nil)

    expect(chair.default_variant.reload.stock_quantity).to eq(10)
  end

  it 'returns the exact stock deducted for a fractional kit after rounding' do
    pair.update!(sale_method: 'fraction')
    pair.kit_components.sole.update!(quantity: '0.333')
    order.items.find_by!(variant: pair.default_variant).update!(quantity: '0.5')

    service.confirm

    expect(chair.default_variant.reload.stock_quantity).to eq(BigDecimal('6.834'))
    expect(order.history.last.fetch('reserved_stock')).to eq(chair.default_variant.id.to_s => '3.166')

    service.cancel(nil)

    expect(chair.default_variant.reload.stock_quantity).to eq(10)
  end

  it 'still cancels a legacy order with no stock snapshot in its confirmation history' do
    service.confirm
    order.update!(history: order.history.map { |entry| entry.except('reserved_stock') })

    service.cancel(nil)

    expect(chair.default_variant.reload.stock_quantity).to eq(10)
  end

  it 'rejects a second confirmation from a request that loaded the open order earlier' do
    stale_service = described_class.new(order: Catalog::Order.find(order.id), user: agent)
    service.confirm

    expect { stale_service.confirm }.to raise_error(CustomExceptions::Catalog::OrderError)
    expect(chair.default_variant.reload.stock_quantity).to eq(5)
    expect(order.reload.history.pluck('event')).to eq(%w[created confirmed])
  end

  it 'restores stock only once for repeated cancellation' do
    service.confirm
    stale_service = described_class.new(order: Catalog::Order.find(order.id), user: agent)
    service.cancel(nil)

    expect { stale_service.cancel(nil) }.to raise_error(CustomExceptions::Catalog::OrderError)
    expect(chair.default_variant.reload.stock_quantity).to eq(10)
  end

  it 'rejects a payment from a request that loaded the order before cancellation' do
    stale_service = described_class.new(order: Catalog::Order.find(order.id), user: agent)
    service.cancel(nil)

    expect { stale_service.add_payment(payment_method: 'pix', amount: '50') }.to raise_error(CustomExceptions::Catalog::OrderError)
    expect(order.payments).to be_empty
  end

  it 'deducts a removed payment only once when another payment still exists' do
    first = service.add_payment(payment_method: 'pix', amount: '50')
    stale_payment = order.payments.find(first.id)
    service.add_payment(payment_method: 'cash', amount: '100')
    service.remove_payment(first)

    expect { service.remove_payment(stale_payment) }.to raise_error(ActiveRecord::RecordNotFound)
    expect(order.reload.paid_amount).to eq(100)
  end

  it 'leaves the stock alone when an open order is cancelled' do
    service.cancel(nil)

    expect(chair.default_variant.reload.stock_quantity).to eq(10)
  end

  it 'derives the payment from the payments, with change in cash and refusing more than the balance' do
    pix = service.add_payment(payment_method: 'pix', amount: '100', reference: 'E123')
    expect(order).to have_attributes(paid_amount: 100, payment_status: 'partial', overall_status: 'awaiting_payment', balance_due: 380)
    expect { service.add_payment(payment_method: 'cash', amount: '381') }.to raise_error(CustomExceptions::Catalog::OrderError)

    cash = service.add_payment(payment_method: 'cash', amount: '380', tendered_amount: '400')
    expect(cash.change_amount).to eq(20)
    expect(order.payment_status).to eq('paid')

    service.remove_payment(pix)
    expect(order).to have_attributes(paid_amount: 380, payment_status: 'partial')
    expect(order.history.pluck('event')).to eq(%w[created payment payment payment_removed])
  end

  it 'keeps documents attached to the order' do
    service.add_attachment(Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/avatar.png'), 'image/png'))
    expect(order.attachments.map { |file| file.filename.to_s }).to eq(['avatar.png'])

    service.remove_attachment(order.attachments.first)
    expect(order.history.pluck('event', 'detail').last).to eq(%w[attachment_removed avatar.png])
  end

  it 'appends attachments to the latest history even when the order was loaded before confirmation' do
    stale_service = described_class.new(order: Catalog::Order.find(order.id), user: agent)
    service.confirm

    stale_service.add_attachment(Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/avatar.png'), 'image/png'))

    expect(order.reload.history.pluck('event')).to eq(%w[created confirmed attachment])
    expect(order.history.find { |entry| entry['event'] == 'confirmed' }['reserved_stock'])
      .to eq(chair.default_variant.id.to_s => '5.0')
  end

  it 'changes the discount only while the order is open' do
    service.update_details(discount: '30')
    expect(order.total).to eq(450)

    service.confirm
    expect { service.update_details(discount: '0') }.to raise_error(CustomExceptions::Catalog::OrderError)
    service.update_details(notes: 'Call before delivering')
    expect(order.reload.notes).to eq('Call before delivering')
  end

  it 'rejects discounts that would reduce the total below payments already recorded' do
    service.add_payment(payment_method: 'pix', amount: '100')

    expect { service.update_details(discount: '381') }
      .to raise_error(CustomExceptions::Catalog::OrderError, /already paid/)
    expect(order.reload).to have_attributes(total: 480, paid_amount: 100, discount: 0)

    service.update_details(discount: '380')

    expect(order.reload).to have_attributes(total: 100, payment_status: 'paid')
  end

  context 'when the customer picks the order up' do
    it 'goes from picked to picked up, and can no longer be cancelled' do
      service.confirm
      expect { service.advance('shipped') }.to raise_error(CustomExceptions::Catalog::OrderError)

      service.advance('ready')
      service.advance('picked_up')

      expect(order).to have_attributes(fulfillment_status: 'picked_up', overall_status: 'completed')
      expect(order.delivered_at).to be_present
      expect { service.cancel(nil) }.to raise_error(CustomExceptions::Catalog::OrderError)
    end
  end

  context 'when the order delivers' do
    let(:delivery_address) { { 'zip_code' => '04538133', 'street' => 'Av. Faria Lima', 'city' => 'São Paulo', 'state' => 'SP' } }

    it 'is picked, shipped and delivered, in order' do
      expect { service.advance('ready') }.to raise_error(CustomExceptions::Catalog::OrderError)
      service.confirm
      expect { service.advance('picked_up') }.to raise_error(CustomExceptions::Catalog::OrderError)

      service.advance('ready')
      service.advance('shipped')
      expect(order.overall_status).to eq('in_transit')
      service.advance('delivered')

      expect(order).to have_attributes(overall_status: 'completed', total: 500)
      expect(order.history.pluck('event')).to eq(%w[created confirmed ready shipped delivered])
    end
  end
end
