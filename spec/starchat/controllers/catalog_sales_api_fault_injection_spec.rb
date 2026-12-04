require 'rails_helper'

# The sales endpoints fed deliberate faults: forged or malformed Mercado Pago notifications,
# agents reaching for orders they can't see, garbage params, and customer data built to
# attack whoever opens the sales export.
RSpec.describe 'Catalog sales API under deliberate faults', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:sofa) { account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 2000, stock_quantity: 5 }]) }

  before { account.enable_features!('catalog') }

  def place_order(contact_name: 'Ana Souza')
    conversation = create(:conversation, account: account, inbox: inbox, contact: create(:contact, account: account, name: contact_name))
    cart_service = Catalog::CartService.new(conversation: conversation, added_by: 'agent')
    cart_service.add_item(variant: sofa.default_variant)
    Catalog::OrderCreationService.new(cart: cart_service.cart, source: 'agent', user: admin).perform
  end

  describe 'Mercado Pago notifications' do
    let(:ts) { '1742505638683' }

    def notify(account_id: account.id, id: 'ORD01', type: 'order', signed_id: id, secret: 'mp-secret', signature: nil)
      signature ||= "ts=#{ts},v1=#{OpenSSL::HMAC.hexdigest('SHA256', secret, "id:#{signed_id.downcase};request-id:req-1;ts:#{ts};")}"
      post "/webhooks/mercado_pago/#{account_id}?data.id=#{id}&type=#{type}",
           params: { type: type, data: { id: id } }.to_json,
           headers: { 'CONTENT_TYPE' => 'application/json', 'x-signature' => signature, 'x-request-id' => 'req-1' }
    end

    it 'refuses unsigned, forged, replayed-for-another-order and wrongly keyed notifications' do
      create(:integrations_hook, :mercado_pago, account: account)

      expect do
        notify(signature: '')
        expect(response).to have_http_status(:unauthorized)
        notify(signature: 'garbage')
        expect(response).to have_http_status(:unauthorized)
        notify(secret: 'another-secret')
        expect(response).to have_http_status(:unauthorized)
        # A real signature for ORD01 sent with another order id.
        notify(id: 'ORD02', signed_id: 'ORD01')
        expect(response).to have_http_status(:unauthorized)
      end.not_to have_enqueued_job(Catalog::MercadoPagoPaymentJob)
    end

    it 'refuses every notification when the stored integration lost its webhook secret' do
      # The integration form requires the secret; this is a record saved around it.
      create(:integrations_hook, :mercado_pago, account: account).update_columns(settings: { access_token: 'APP_USR-token', webhook_secret: '' })

      expect { notify(secret: '') }.not_to have_enqueued_job(Catalog::MercadoPagoPaymentJob)
      expect(response).to have_http_status(:unauthorized)
    end

    it 'answers not found for an account without the integration or that does not exist' do
      notify
      expect(response).to have_http_status(:not_found)

      notify(account_id: 0)
      expect(response).to have_http_status(:not_found)
    end

    it 'acknowledges, without reading, a signed notification about something other than an order' do
      create(:integrations_hook, :mercado_pago, account: account)

      expect { notify(type: 'payment') }.not_to have_enqueued_job(Catalog::MercadoPagoPaymentJob)
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'orders' do
    let(:order) { place_order }
    let(:url) { "/api/v1/accounts/#{account.id}/catalog/orders/#{order.id}" }

    it "keeps an agent out of an order from an inbox they don't work in" do
      get url, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)

      post "#{url}/payments", params: { payment_method: 'pix', amount: '2000' }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
      post "#{url}/cancel", headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
      expect(order.reload).to have_attributes(paid_amount: 0, status: 'open')
    end

    it "keeps another account's admin out" do
      outsider = create(:user, account: create(:account), role: :administrator)

      get url, headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'answers garbage payments with an error and saves nothing' do
      headers = admin.create_new_auth_token
      [{ payment_method: 'pix', amount: 'abc' }, { payment_method: 'pix', amount: '' }, { payment_method: 'pix' },
       { payment_method: 'bitcoin', amount: '10' }, { payment_method: 'pix', amount: '9999999' }].each do |params|
        post "#{url}/payments", params: params, headers: headers, as: :json
        expect(response.status).to be_in([400, 422]), "#{params} answered #{response.status}"
      end

      expect(order.reload.paid_amount).to eq(0)
    end

    it "can't remove a payment of another order through this one" do
      other = place_order
      payment = Catalog::OrderService.new(order: other, user: admin).add_payment(payment_method: 'cash', amount: '100')

      delete "#{url}/payments/#{payment.id}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      expect(other.reload.paid_amount).to eq(100)
    end

    it 'searches by a CNPJ-sized number, SQL and LIKE wildcards without failing or matching everything' do
      order
      headers = admin.create_new_auth_token
      index = "/api/v1/accounts/#{account.id}/catalog/orders"

      ['12.345.678/0001-90', "' OR 1=1 --", '%', '_'].each do |query|
        get index, params: { q: query }, headers: headers
        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['payload']).to be_empty, "#{query} matched orders"
      end
    end
  end

  describe 'sales report' do
    let(:url) { "/api/v1/accounts/#{account.id}/catalog/sales_report" }
    let(:period) { { since: 1.day.ago.to_i, until: 1.minute.from_now.to_i } }

    it 'exports customer names built as spreadsheet formulas as plain text' do
      ['=HYPERLINK("http://evil.test","Click")', '+1+1', '-2+3', '@SUM(A1)', "\tTabbed"].each { |name| place_order(contact_name: name) }
      place_order(contact_name: 'Ana Souza')

      get "#{url}/export", params: period, headers: admin.create_new_auth_token

      names = CSV.parse(response.body, headers: true).map { |row| row[8] }
      expect(names).to eq(["'=HYPERLINK(\"http://evil.test\",\"Click\")", "'+1+1", "'-2+3", "'@SUM(A1)", "'\tTabbed", 'Ana Souza'])
    end

    it 'exports a CPF that starts with zero formatted, so spreadsheets keep the zero' do
      place_order.update!(customer_document: '01234567890')

      get "#{url}/export", params: period, headers: admin.create_new_auth_token

      expect(CSV.parse(response.body, headers: true).map { |row| row[9] }).to eq(['012.345.678-90'])
    end

    it 'refuses a breakdown that is not one, and reads an unknown timezone as UTC' do
      place_order
      headers = admin.create_new_auth_token

      %w[orders sales perform destroy].each do |name|
        get "#{url}/breakdown", params: period.merge(name: name), headers: headers
        expect(response).to have_http_status(:bad_request), "#{name} answered #{response.status}"
      end

      get url, params: period.merge(timezone: "Mars/Olympus'; DROP TABLE catalog_orders;--"), headers: headers
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['summary']['orders']).to eq(1)
    end

    it 'keeps agents out and refuses periods that are not one' do
      get url, params: period, headers: agent.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)

      [{ since: period[:until], until: period[:since] }, { since: 'yesterday', until: period[:until] }, {}].each do |params|
        get url, params: params, headers: admin.create_new_auth_token
        expect(response).to have_http_status(:bad_request)
      end
    end
  end
end
