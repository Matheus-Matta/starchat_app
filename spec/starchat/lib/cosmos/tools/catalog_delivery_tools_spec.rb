require 'rails_helper'

RSpec.describe 'Cosmos catalog delivery tools' do
  let(:account) { create(:account) }
  let(:assistant) { create(:cosmos_assistant, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) { create(:conversation, account: account, contact: contact) }
  let(:tool_context) { Struct.new(:state, :context).new({ conversation: { id: conversation.id } }, {}) }
  let!(:carrier) do
    account.catalog_freight_tables.create!(name: 'Carrier', lead_days: 3, zip_ranges_attributes: [
                                             { zip_start: '01000000', zip_end: '09999999', value: 39.9, label: 'Greater SP' }
                                           ])
  end
  let(:sofa) { account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 2000, stock_quantity: 5 }]) }

  before do
    stub_request(:get, 'https://cep.awesomeapi.com.br/json/04538133')
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { address: 'Av. Faria Lima', district: 'Itaim Bibi', city: 'São Paulo', state: 'SP' }.to_json)
  end

  it 'saves the address filled in by the CEP and returns the freight options of the cart' do
    Catalog::CartService.new(conversation: conversation, added_by: 'ai').add_item(variant: sofa.default_variant)

    result = JSON.parse(Cosmos::Tools::SaveCustomerAddressTool.new(assistant).perform(tool_context, zip_code: '04538-133', number: '3477'))

    expect(result['saved']).to eq('Av. Faria Lima, 3477 - Itaim Bibi - São Paulo/SP - CEP 04538-133')
    expect(result['delivery']['freight_options']).to eq([{ 'table_id' => carrier.id, 'name' => 'Carrier', 'price' => '39.9',
                                                           'business_days' => 3, 'detail' => 'Greater SP' }])
    expect(contact.catalog_addresses.first).to have_attributes(is_default: true, street: 'Av. Faria Lima')
  end

  it 'quotes a CEP without opening a cart, and says why a table does not deliver' do
    result = JSON.parse(Cosmos::Tools::QuoteFreightTool.new(assistant).perform(tool_context, zip_code: '20040-020'))

    expect(result).to eq([{ 'table_id' => carrier.id, 'name' => 'Carrier', 'unavailable' => 'CEP 20040020 is in no range of Carrier' }])
    expect(Catalog::Cart.open_for(conversation)).to be_nil
  end

  it 'saves only a valid CPF or CNPJ' do
    tool = Cosmos::Tools::SaveCustomerDocumentTool.new(assistant)

    expect(tool.perform(tool_context, document: '529.982.247-24')).to start_with('Not done')
    expect(tool.perform(tool_context, document: '529.982.247-25')).to eq('Saved the CPF')
    expect(contact.catalog_customer_profile).to have_attributes(document: '52998224725', document_source: 'cosmos')
  end

  it 'tells the store overview: categories, services and delivery areas' do
    account.catalog_products.create!(name: 'Assembly', product_type: 'service', variants_attributes: [{ sku: 'MONT', price: 150 }])
    sofa.default_variant.update!(promotional_price: 1800)
    account.catalog_products.create!(name: 'Bed', variants_attributes: [{ sku: 'BED', price: 900, promotional_price: 800,
                                                                          promotion_ends_at: 1.day.ago, promotion_starts_at: 2.days.ago }])

    result = JSON.parse(Cosmos::Tools::CatalogOverviewTool.new(assistant).perform(tool_context))

    expect(result['services']).to contain_exactly(include('name' => 'Assembly', 'price' => '150.0'))
    expect(result['on_promotion']).to contain_exactly(include('product' => 'Sofa', 'price' => '1800.0', 'regular_price' => '2000.0'))
    # Without Mercado Pago the sale offers no payment, unless the account places orders without it.
    expect(result['payment_options']).to eq([])
    account.update!(catalog_place_order_without_payment: true)
    expect(JSON.parse(Cosmos::Tools::CatalogOverviewTool.new(assistant).perform(tool_context))['payment_options'])
      .to eq([{ 'name' => 'Pay on delivery', 'methods' => ['Cash', 'Pix', 'Credit card', 'Debit card'] },
              { 'name' => 'Arrange payment', 'arranged_with_seller' => true }])
    expect(result['freight_tables']).to eq([{ 'name' => 'Carrier', 'kind' => 'zip_range', 'business_days' => 3,
                                              'zip_ranges' => ['Greater SP 01000000-09999999 39.9'] }])
  end

  describe 'the sale, step by step' do
    let(:conversation) { create(:conversation, account: account, contact: contact, inbox: channel.inbox) }
    let(:channel) { create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }

    before do
      stub_request(:get, /message_templates/)
      Catalog::CartService.new(conversation: conversation, added_by: 'ai').add_item(variant: sofa.default_variant)
    end

    it 'asks the details, confirms the address, lists the freight, sums up and takes the payment on delivery' do
      expect { Cosmos::Tools::ConfirmAddressTool.new(assistant).perform(tool_context) }
        .to raise_error(CustomExceptions::Catalog::FlowError, /the sale is at the shopping step/)
      expect(JSON.parse(Cosmos::Tools::StartCheckoutTool.new(assistant).perform(tool_context))['next'])
        .to start_with('Ask the customer for their CPF')
      expect(JSON.parse(Cosmos::Tools::SaveCustomerDocumentTool.new(assistant).perform(tool_context, document: '529.982.247-25'))['next'])
        .to start_with('Ask the customer for their CEP')
      expect(JSON.parse(Cosmos::Tools::LookupZipTool.new(assistant).perform(tool_context, zip_code: '04538-133')))
        .to include('street' => 'Av. Faria Lima', 'district' => 'Itaim Bibi')

      Cosmos::Tools::SaveCustomerAddressTool.new(assistant).perform(tool_context, zip_code: '04538133', number: '3477')
      address = conversation.messages.find(tool_context.state[:catalog_message_id])
      expect(address.content).to include('Av. Faria Lima, 3477')
      expect(address.content_attributes['items'].pluck('title')).to eq(['Confirm address', 'Change address'])

      Cosmos::Tools::ConfirmAddressTool.new(assistant).perform(tool_context)
      freight = conversation.messages.find(tool_context.state[:catalog_message_id])
      expect(freight.content_attributes['catalog_list']['rows'])
        .to eq([{ 'id' => "freight:#{carrier.id}", 'title' => 'Carrier', 'description' => 'R$ 39,90 · 3 business days' }])

      Cosmos::Tools::ChooseFreightTool.new(assistant).perform(tool_context, option: 'carrier')
      summary = conversation.messages.find(tool_context.state[:catalog_message_id])
      expect(summary.content).to start_with('Order summary:').and include('Total: R$ 2.039,90')
      expect(summary.content_attributes['items'].pluck('title')).to eq(['Go to payment'])

      create(:integrations_hook, :mercado_pago, account: account)
      Cosmos::Tools::GoToPaymentTool.new(assistant).perform(tool_context)
      payment = conversation.messages.find(tool_context.state[:catalog_message_id])
      expect(payment.content_attributes['items'].pluck('title')).to eq(['Pix', 'Credit card', 'Pay on delivery'])

      Cosmos::Tools::ChoosePaymentTool.new(assistant).perform(tool_context, option: 'Pay on delivery')
      methods = conversation.messages.find(tool_context.state[:catalog_message_id])
      expect(methods.content_attributes['catalog_list']['rows'].pluck('title')).to eq(['Cash', 'Pix', 'Credit card', 'Debit card'])

      placed = JSON.parse(Cosmos::Tools::ChooseDeliveryMethodTool.new(assistant).perform(tool_context, option: 'Cash'))
      expect(placed['order_number']).to eq(1)
      expect(conversation.messages.find(tool_context.state[:catalog_message_id]).content)
        .to include('Order #1 confirmed!', 'paid on delivery with Cash')
      expect(account.catalog_orders.last).to have_attributes(source: 'ai', payment_method: 'cash', pay_on_delivery: true, total: 2039.9)
      expect(JSON.parse(Cosmos::Tools::ViewOrdersTool.new(assistant).perform(tool_context)).pluck('number')).to eq([1])
    end

    it 'places a Pix order with the Mercado Pago button' do
      create(:integrations_hook, :mercado_pago, account: account)
      stub_request(:post, 'https://api.mercadopago.com/v1/orders')
        .to_return(status: 201, body: { id: 'ORD01', checkout_url: 'https://mp.test/pay' }.to_json, headers: { 'Content-Type' => 'application/json' })
      Cosmos::Tools::SaveCustomerDocumentTool.new(assistant).perform(tool_context, document: '529.982.247-25')
      Cosmos::Tools::SaveCustomerAddressTool.new(assistant).perform(tool_context, zip_code: '04538133', number: '1')
      Cosmos::Tools::StartCheckoutTool.new(assistant).perform(tool_context)
      Cosmos::Tools::ConfirmAddressTool.new(assistant).perform(tool_context)
      Cosmos::Tools::ChooseFreightTool.new(assistant).perform(tool_context, option: carrier.id.to_s)
      Cosmos::Tools::GoToPaymentTool.new(assistant).perform(tool_context)

      Cosmos::Tools::ChoosePaymentTool.new(assistant).perform(tool_context, option: 'pix')

      reply = conversation.messages.find(tool_context.state[:catalog_message_id])
      expect(reply.content).to start_with('Order #1 confirmed!').and end_with('https://mp.test/pay')
      expect(reply.content_attributes['cta_url']).to eq('url' => 'https://mp.test/pay', 'display_text' => 'Pay now')
      expect(account.catalog_orders.last.checkout).to include('option' => 'pix')
    end

    it 'refuses a payment selection after another request changes the cart' do
      cart = Catalog::Cart.open_for(conversation)
      cart.update!(checkout_step: 'delivery_method')
      flow = Catalog::SalesFlowService.new(conversation: conversation, sender: assistant)
      flow.cart
      Catalog::CartService.new(conversation: conversation, added_by: 'agent').add_item(variant: sofa.default_variant)

      expect { flow.choose_delivery_method('cash') }.to raise_error(CustomExceptions::Catalog::FlowError, /shopping step/)
      expect(account.catalog_orders).to be_empty
      expect(cart.reload.payment_method).to be_nil
    end

    it 'preserves the checkout step when creating the order fails' do
      cart = Catalog::Cart.open_for(conversation)
      cart.items.destroy_all
      cart.update!(checkout_step: 'delivery_method')
      flow = Catalog::SalesFlowService.new(conversation: conversation, sender: assistant)

      expect { flow.choose_delivery_method('cash') }.to raise_error(CustomExceptions::Catalog::OrderError, /Add items/)
      expect(cart.reload).to have_attributes(checkout_step: 'delivery_method', payment_method: nil, pay_on_delivery: false)
      expect(account.catalog_orders).to be_empty
    end

    it 'hands the ready sale to a seller when online payment is not set up' do
      Cosmos::Tools::SaveCustomerDocumentTool.new(assistant).perform(tool_context, document: '529.982.247-25')
      Cosmos::Tools::SaveCustomerAddressTool.new(assistant).perform(tool_context, zip_code: '04538133', number: '1')
      Cosmos::Tools::StartCheckoutTool.new(assistant).perform(tool_context)
      Cosmos::Tools::ConfirmAddressTool.new(assistant).perform(tool_context)
      Cosmos::Tools::ChooseFreightTool.new(assistant).perform(tool_context, option: 'Carrier')
      tool_context.state.delete(:catalog_message_id)

      result = JSON.parse(Cosmos::Tools::GoToPaymentTool.new(assistant).perform(tool_context))

      expect(result['next']).to start_with('The store offers no payment here')
      expect(result).not_to have_key('sent_to_customer')
      expect(tool_context.state[:catalog_message_id]).to be_nil
      expect(conversation.messages.where(private: true).last.content).to start_with('Sale ready, only the payment is missing')
      expect(account.catalog_orders).to be_empty
    end

    context 'when the account places orders without online payment' do
      before do
        account.update!(catalog_place_order_without_payment: true)
        Cosmos::Tools::SaveCustomerDocumentTool.new(assistant).perform(tool_context, document: '529.982.247-25')
        Cosmos::Tools::SaveCustomerAddressTool.new(assistant).perform(tool_context, zip_code: '04538133', number: '1')
        Cosmos::Tools::StartCheckoutTool.new(assistant).perform(tool_context)
        Cosmos::Tools::ConfirmAddressTool.new(assistant).perform(tool_context)
        Cosmos::Tools::ChooseFreightTool.new(assistant).perform(tool_context, option: 'Carrier')
      end

      it 'offers paying on delivery and places the order with the way the customer picked' do
        Cosmos::Tools::GoToPaymentTool.new(assistant).perform(tool_context)
        payment = conversation.messages.find(tool_context.state[:catalog_message_id])
        expect(payment.content_attributes['items'].pluck('title')).to eq(['Pay on delivery', 'Arrange payment'])

        Cosmos::Tools::ChoosePaymentTool.new(assistant).perform(tool_context, option: 'Pay on delivery')
        Cosmos::Tools::ChooseDeliveryMethodTool.new(assistant).perform(tool_context, option: 'Pix')

        expect(account.catalog_orders.sole).to have_attributes(payment_method: 'pix', pay_on_delivery: true)
        expect(conversation.messages.find(tool_context.state[:catalog_message_id]).content).to include('paid on delivery with Pix')
      end

      it 'places the order for a seller to arrange the payment' do
        Cosmos::Tools::GoToPaymentTool.new(assistant).perform(tool_context)

        result = JSON.parse(Cosmos::Tools::ChoosePaymentTool.new(assistant).perform(tool_context, option: 'Arrange payment'))

        expect(account.catalog_orders.sole).to have_attributes(number: 1, payment_method: nil, pay_on_delivery: false, source: 'ai')
        expect(result).to include('order_number' => 1, 'next' => start_with('The order was placed without online payment'))
        expect(conversation.messages.find(tool_context.state[:catalog_message_id]).content)
          .to start_with('Order #1 confirmed!').and include('A seller will contact you here shortly to arrange the payment.')
        expect(conversation.messages.where(private: true)).to be_empty
      end

      it 'places the order at once when paying on delivery is off' do
        Catalog::PaymentOptions.new(account).update('on_delivery' => { 'enabled' => false })

        result = JSON.parse(Cosmos::Tools::GoToPaymentTool.new(assistant).perform(tool_context))

        expect(result).to include('order_number' => 1, 'next' => start_with('The order was placed without online payment'))
        expect(account.catalog_orders.sole).to have_attributes(payment_method: nil, pay_on_delivery: false)
      end
    end

    it 'quotes the address on file without moving the sale back, and lets the model explain a refused step' do
      Cosmos::Tools::SaveCustomerDocumentTool.new(assistant).perform(tool_context, document: '529.982.247-25')
      Cosmos::Tools::SaveCustomerAddressTool.new(assistant).perform(tool_context, zip_code: '04538133', number: '1')
      Cosmos::Tools::StartCheckoutTool.new(assistant).perform(tool_context)
      Cosmos::Tools::ConfirmAddressTool.new(assistant).perform(tool_context)
      Cosmos::Tools::ChooseFreightTool.new(assistant).perform(tool_context, option: 'Carrier')
      carrier.zip_ranges.first.update!(value: 49.9)

      quote = JSON.parse(Cosmos::Tools::QuoteFreightTool.new(assistant).perform(tool_context))

      expect(quote.sole).to include('name' => 'Carrier', 'price' => '49.9')
      expect(Catalog::Cart.open_for(conversation)).to have_attributes(checkout_step: 'review', freight: include('value' => '39.9'))
      expect(Cosmos::Tools::ConfirmAddressTool.new(assistant).execute(tool_context)).to start_with('Not done')
      expect(tool_context.state).not_to have_key(:catalog_message_id)
    end

    it 'goes back to shopping when the cart changes midway' do
      Cosmos::Tools::SaveCustomerDocumentTool.new(assistant).perform(tool_context, document: '529.982.247-25')
      Cosmos::Tools::StartCheckoutTool.new(assistant).perform(tool_context)

      Catalog::CartService.new(conversation: conversation, added_by: 'ai').add_item(variant: sofa.default_variant)

      expect(Catalog::Cart.open_for(conversation).checkout_step).to be_nil
    end
  end
end
