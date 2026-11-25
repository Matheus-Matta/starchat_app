require 'rails_helper'

RSpec.describe 'Webhooks::MercadoPagoController', type: :request do
  let(:account) { create(:account) }
  let(:body) { { action: 'order.processed', type: 'order', data: { id: 'ORD01' } }.to_json }
  let(:ts) { '1742505638683' }
  let(:valid_signature) do
    "ts=#{ts},v1=#{OpenSSL::HMAC.hexdigest('SHA256', 'mp-secret', "id:ord01;request-id:req-1;ts:#{ts};")}"
  end

  def notify(signature)
    post "/webhooks/mercado_pago/#{account.id}?data.id=ORD01&type=order",
         params: body, headers: { 'CONTENT_TYPE' => 'application/json', 'x-signature' => signature, 'x-request-id' => 'req-1' }
  end

  before { create(:integrations_hook, :mercado_pago, account: account) }

  it 'reads a signed order notification' do
    expect { notify(valid_signature) }.to have_enqueued_job(Catalog::MercadoPagoPaymentJob).with(account.id, 'ORD01')
    expect(response).to have_http_status(:ok)
  end

  it 'refuses a notification without the signature of the secret' do
    expect { notify("ts=#{ts},v1=forged") }.not_to have_enqueued_job(Catalog::MercadoPagoPaymentJob)
    expect(response).to have_http_status(:unauthorized)
  end
end
