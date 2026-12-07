require 'rails_helper'

RSpec.describe Api::V1::Accounts::Channels::EvolutionChannelController, type: :controller do
  include Devise::Test::ControllerHelpers

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:evolution_client) { instance_double(Evolution::Client) }

  before do
    allow(Evolution::Client).to receive(:new).and_return(evolution_client)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:fetch).and_call_original

    allow(ENV).to receive(:[]).with('AUTHENTICATION_API_KEY').and_return('test-api-key')
    allow(ENV).to receive(:[]).with('EVOLUTION_BASE_URL').and_return('http://evolution.test')

    allow(ENV).to receive(:fetch).with('EVOLUTION_BASE_URL').and_return('http://evolution.test')
    allow(ENV).to receive(:fetch).with('AUTHENTICATION_API_KEY').and_return('test-api-key')
    allow(ENV).to receive(:fetch).with('EVOLUTION_HTTP_OPEN_TIMEOUT', 180).and_return(180)
    allow(ENV).to receive(:fetch).with('EVOLUTION_HTTP_READ_TIMEOUT', 180).and_return(180)
  end

  context 'when unauthenticated' do
    it 'returns unauthorized' do
      post :create, params: { account_id: account.id }
      expect(response).to have_http_status(:unauthorized)
    end
  end

  context 'when authenticated' do
    before do
      auth_headers = admin.create_new_auth_token
      request.headers.merge!(auth_headers)
    end

    describe 'POST #create' do
      let(:create_params) do
        {
          account_id: account.id,
          evolution_channel: { name: 'Test WhatsApp' }
        }
      end

      let(:evolution_response) do
        {
          'instance' => {
            'instanceId' => 'inst_123',
            'status' => 'created'
          },
          'hash' => 'new-api-key'
        }
      end

      context 'when successful' do
        before do
          allow(evolution_client).to receive(:create_instance).and_return(evolution_response)
        end

        it 'creates a channel and inbox' do
          expect do
            post :create, params: create_params
          end.to change(Channel::Evolution, :count).by(1)
                                                   .and change(Inbox, :count).by(1)

          expect(response).to have_http_status(:created)

          json_response = response.parsed_body
          expect(json_response['inbox']['name']).to eq('Test WhatsApp')
          expect(json_response['channel']['provider_config']).to include('instance_id' => 'inst_123')
        end
      end

      context 'when evolution api fails' do
        before do
          allow(evolution_client).to receive(:create_instance).and_raise(StandardError.new('API Error'))
        end

        it 'returns unprocessable_entity' do
          post :create, params: create_params
          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body['message']).to eq('API Error')
        end
      end
    end

    describe 'GET #show' do
      let!(:channel) { Channel::Evolution.create!(account: account, instance_name: 'test_inst', api_key: 'key') }
      let!(:inbox) { create(:inbox, channel: channel, account: account) }

      it 'returns the channel details' do
        get :show, params: { account_id: account.id, id: channel.id }

        expect(response).to have_http_status(:ok)
        json_response = response.parsed_body
        expect(json_response['channel']['id']).to eq(channel.id)
      end
    end

    describe 'POST #restart' do
      let!(:channel) { Channel::Evolution.create!(account: account, instance_name: 'test_inst', api_key: 'key') }

      it 'restarts the instance' do
        allow(evolution_client).to receive(:restart_instance).with('test_inst').and_return({ 'instance' => { 'state' => 'open' } })

        post :restart, params: { account_id: account.id, id: channel.id }

        expect(response).to have_http_status(:ok)
        expect(channel.reload.state).to eq('open')
      end

      it 'falls back to connect on timeout' do
        allow(evolution_client).to receive(:restart_instance).and_raise(Timeout::Error)
        allow(controller).to receive(:connect)

        post :restart, params: { account_id: account.id, id: channel.id }

        expect(controller).to have_received(:connect)
      end
    end

    describe 'DELETE #disconnect' do
      let!(:channel) { Channel::Evolution.create!(account: account, instance_name: 'test_inst', api_key: 'key', state: 'open') }

      it 'logs out and updates state' do
        allow(evolution_client).to receive(:logout_instance).with('test_inst')

        delete :disconnect, params: { account_id: account.id, id: channel.id }

        expect(response).to have_http_status(:no_content)
        expect(channel.reload.state).to eq('disconnected')
      end

      it 'tries delete if logout fails' do
        allow(evolution_client).to receive(:logout_instance).and_raise(StandardError)
        allow(evolution_client).to receive(:delete_instance).with('test_inst')

        delete :disconnect, params: { account_id: account.id, id: channel.id }

        expect(channel.reload.state).to eq('disconnected')
      end
    end

    describe 'POST #migrate_to_whatsapp' do
      let!(:channel) { Channel::Evolution.create!(account: account, instance_name: 'test_inst', api_key: 'key') }
      let!(:inbox) { create(:inbox, channel: channel, account: account) }

      let(:migrate_params) do
        {
          account_id: account.id,
          id: channel.id,
          whatsapp_channel: {
            phone_number: '+1234567890',
            api_key: 'cloud_key',
            phone_number_id: '111',
            business_account_id: '222',
            app_secret: 'app_secret'
          }
        }
      end

      context 'when the credentials are valid' do
        before do
          stub_request(:get, %r{graph\.facebook\.com/.+/222/message_templates})
            .to_return(status: 200, body: { data: [] }.to_json, headers: { 'Content-Type' => 'application/json' })

          # Validation also checks that phone_number_id belongs to the WABA.
          stub_request(:get, %r{graph\.facebook\.com/.+/222/phone_numbers})
            .to_return(status: 200, body: { data: [{ id: '111' }] }.to_json,
                       headers: { 'Content-Type' => 'application/json' })

          setup_service = instance_double(Whatsapp::WebhookSetupService)
          allow(Whatsapp::WebhookSetupService).to receive(:new).and_return(setup_service)
          allow(setup_service).to receive(:perform)

          allow(evolution_client).to receive(:logout_instance)
          allow(evolution_client).to receive(:delete_instance)
        end

        it 'repoints the inbox to a new Channel::Whatsapp' do
          post :migrate_to_whatsapp, params: migrate_params

          expect(response).to have_http_status(:ok)
          json_response = response.parsed_body
          expect(json_response['inbox']['id']).to eq(inbox.id)
          expect(json_response['needs_reauthorization']).to be(false)
          expect(inbox.reload.channel_type).to eq('Channel::Whatsapp')
        end
      end

      context 'when migrating through embedded signup' do
        let(:migrate_params) do
          {
            account_id: account.id,
            id: channel.id,
            whatsapp_channel: {
              code: 'auth-code-123',
              business_id: 'business-1',
              waba_id: '222',
              phone_number_id: '111'
            }
          }
        end

        before do
          stub_request(:get, %r{graph\.facebook\.com/.+/222/message_templates})
            .to_return(status: 200, body: { data: [] }.to_json, headers: { 'Content-Type' => 'application/json' })
          stub_request(:get, 'https://graph.facebook.com/v14.0/222/phone_numbers?access_token=exchanged-token&fields=id&limit=100')
            .to_return(status: 200, body: { data: [{ id: '111' }] }.to_json, headers: { 'Content-Type' => 'application/json' })

          allow(Whatsapp::TokenExchangeService).to receive(:new)
            .and_return(instance_double(Whatsapp::TokenExchangeService, perform: 'exchanged-token'))
          allow(Whatsapp::PhoneInfoService).to receive(:new)
            .and_return(
              instance_double(
                Whatsapp::PhoneInfoService,
                perform: { phone_number_id: '111', phone_number: '+1234567890', business_name: 'Acme' }
              )
            )

          setup_service = instance_double(Whatsapp::WebhookSetupService)
          allow(Whatsapp::WebhookSetupService).to receive(:new).and_return(setup_service)
          allow(setup_service).to receive(:perform)

          allow(evolution_client).to receive(:logout_instance)
          allow(evolution_client).to receive(:delete_instance)
        end

        it 'migrates without any manually supplied token' do
          post :migrate_to_whatsapp, params: migrate_params

          expect(response).to have_http_status(:ok)
          expect(inbox.reload.channel_type).to eq('Channel::Whatsapp')
          expect(inbox.channel.provider_config).to include('source' => 'embedded_signup')
        end

        it 'returns unprocessable_entity when Meta rejects the code' do
          allow(Whatsapp::TokenExchangeService).to receive(:new)
            .and_return(instance_double(Whatsapp::TokenExchangeService).tap do |token_service|
              allow(token_service).to receive(:perform).and_raise(StandardError.new('No access token in response'))
            end)

          post :migrate_to_whatsapp, params: migrate_params

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body['message']).to eq('No access token in response')
          expect(inbox.reload.channel_type).to eq('Channel::Evolution')
        end
      end

      context 'when the credentials are invalid' do
        before do
          stub_request(:get, %r{graph\.facebook\.com/.+/222/message_templates})
            .to_return(status: 401)
        end

        it 'returns unprocessable_entity and leaves the inbox untouched' do
          post :migrate_to_whatsapp, params: migrate_params

          expect(response).to have_http_status(:unprocessable_entity)
          expect(inbox.reload.channel_type).to eq('Channel::Evolution')
        end
      end
    end
  end
end
