require 'rails_helper'

RSpec.describe Catalog::CartDeliveryService do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) { create(:conversation, account: account, contact: contact) }
  let(:cart) { Catalog::Cart.create!(account: account, conversation: conversation, contact: contact, source: 'agent') }
  let!(:carrier) do
    account.catalog_freight_tables.create!(name: 'Carrier', lead_days: 3, zip_ranges_attributes: [
                                             { zip_start: '01000000', zip_end: '09999999', value: 39.9 }
                                           ])
  end
  let!(:express) do
    account.catalog_freight_tables.create!(name: 'Express', lead_days: 1, zip_ranges_attributes: [
                                             { zip_start: '04000000', zip_end: '04999999', value: 59.9 }
                                           ])
  end

  before do
    contact.create_catalog_customer_profile!(account: account, document: '529.982.247-25')
    contact.catalog_addresses.create!(account: account, zip_code: '04538-133', street: 'Av. Faria Lima', number: '3477', city: 'São Paulo',
                                      state: 'SP')
  end

  it 'copies the document and the default address and quotes every table for it' do
    described_class.new(cart: cart).refresh

    expect(cart.customer_document).to eq('52998224725')
    expect(cart.delivery_address).to include('zip_code' => '04538133', 'street' => 'Av. Faria Lima')
    expect(cart.billing_address).to be_nil
    expect(cart.freight_options.map { |option| option.values_at('name', 'value', 'lead_days') })
      .to eq([['Carrier', '39.9', 3], ['Express', '59.9', 1]])
    expect(cart.freight).to be_nil
  end

  it 'adds the chosen freight to the total and keeps it on a new quote' do
    cart.items.create!(sku: 'SOFA', name: 'Sofa', quantity: 1, unit_price: 1000, added_by: 'agent')
    service = described_class.new(cart: cart)
    service.refresh
    service.choose(express.id)
    express.zip_ranges.first.update!(value: 49.9)

    service.refresh

    expect(cart.freight).to include('name' => 'Express', 'value' => '49.9')
    expect(cart.total).to eq(1049.9)
  end

  it 'keeps the chosen freight and the checkout step when the table fails to quote the same CEP' do
    service = described_class.new(cart: cart)
    service.refresh
    service.choose(express.id)
    cart.update!(checkout_step: 'review')
    express.zip_ranges.first.update!(zip_start: '05000000', zip_end: '05999999')

    service.refresh

    expect(cart.freight).to include('name' => 'Express', 'value' => '59.9')
    expect(cart.checkout_step).to eq('review')
  end

  it 'bills to the billing address when the customer asked for it' do
    billing = contact.catalog_addresses.create!(account: account, zip_code: '20040020', street: 'Rua do Rosário', city: 'Rio de Janeiro',
                                                state: 'RJ', is_billing: true)
    contact.catalog_customer_profile.update!(billing_same_as_delivery: false)

    described_class.new(cart: cart).refresh

    expect(cart.billing_address['id']).to eq(billing.id)
  end

  it 'refuses a freight the address has no quote for' do
    described_class.new(cart: cart).refresh

    expect { described_class.new(cart: cart).choose(0) }.to raise_error(CustomExceptions::Catalog::CartError)
  end

  it 'quotes the open carts again when the delivery address changes' do
    cart
    expect { contact.catalog_addresses.first.update!(zip_code: '01001000') }.to have_enqueued_job(Catalog::CartFreightJob).with(contact)
  end

  it 'drops the delivery of open carts when the last address goes' do
    described_class.new(cart: cart).refresh

    perform_enqueued_jobs(only: Catalog::CartFreightJob) { contact.catalog_addresses.first.destroy! }

    expect(cart.reload).to have_attributes(delivery_address: nil, freight_options: [], freight: nil)
  end
end
