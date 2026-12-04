require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Cosmos::CustomTools', type: :request do
  let(:account) { create(:account) }
  let(:assistant) { create(:cosmos_assistant, account: account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }

  before { account.enable_features!('custom_tools') }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  describe 'GET /api/v1/accounts/{account.id}/cosmos/custom_tools' do
    context 'when it is an un-authenticated user' do
      it 'returns unauthorized status' do
        get "/api/v1/accounts/#{account.id}/cosmos/custom_tools"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an agent' do
      it 'returns success status' do
        create_list(:cosmos_custom_tool, 3, account: account)
        get "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(json_response[:payload].length).to eq(3)
      end
    end

    context 'when it is an admin' do
      it 'returns success status and custom tools' do
        create_list(:cosmos_custom_tool, 5, account: account)
        get "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(json_response[:payload].length).to eq(5)
      end

      it 'returns only enabled custom tools' do
        create(:cosmos_custom_tool, account: account, enabled: true)
        create(:cosmos_custom_tool, account: account, enabled: false)
        get "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(json_response[:payload].length).to eq(2)
      end
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/cosmos/custom_tools/{id}' do
    let(:custom_tool) { create(:cosmos_custom_tool, account: account) }

    context 'when it is an un-authenticated user' do
      it 'returns unauthorized status' do
        get "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an agent' do
      it 'returns success status and custom tool' do
        get "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}",
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(json_response[:id]).to eq(custom_tool.id)
        expect(json_response[:title]).to eq(custom_tool.title)
      end
    end

    context 'when custom tool does not exist' do
      it 'returns not found status' do
        get "/api/v1/accounts/#{account.id}/cosmos/custom_tools/999999",
            headers: agent.create_new_auth_token

        expect(response).to have_http_status(:not_found)
      end
    end

    it 'returns the number of enabled scenarios referencing the tool' do
      custom_tool.update!(slug: 'custom_fetch-order')
      instruction = 'Use [@Fetch Order](tool://custom_fetch-order) to get order details'
      create(:cosmos_scenario, assistant: assistant, account: account, instruction: instruction, enabled: true)
      create(:cosmos_scenario, assistant: assistant, account: account, instruction: instruction, enabled: false)

      get "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}",
          headers: admin.create_new_auth_token,
          as: :json

      expect(response).to have_http_status(:success)
      expect(json_response[:enabled_scenarios_count]).to eq(1)
    end

    it 'returns headers only to administrators' do
      custom_tool.update!(headers: { 'X-Tenant-Id' => 'acme' })

      get "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}",
          headers: admin.create_new_auth_token,
          as: :json
      expect(json_response[:headers]).to eq({ 'X-Tenant-Id': 'acme' })

      get "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}",
          headers: agent.create_new_auth_token,
          as: :json
      expect(json_response).not_to have_key(:headers)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/cosmos/custom_tools' do
    let(:valid_attributes) do
      {
        custom_tool: {
          title: 'Fetch Order Status',
          description: 'Fetches order status from external API',
          endpoint_url: 'https://api.example.com/orders/{{ order_id }}',
          http_method: 'GET',
          enabled: true,
          param_schema: [
            { name: 'order_id', type: 'string', description: 'The order ID', required: true }
          ]
        }
      }
    end

    context 'when it is an un-authenticated user' do
      it 'returns unauthorized status' do
        post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
             params: valid_attributes
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an agent' do
      it 'returns unauthorized status' do
        post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
             params: valid_attributes,
             headers: agent.create_new_auth_token
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an admin' do
      it 'creates a new custom tool and returns success status' do
        post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
             params: valid_attributes,
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(json_response[:title]).to eq('Fetch Order Status')
        expect(json_response[:description]).to eq('Fetches order status from external API')
        expect(json_response[:enabled]).to be(true)
        expect(json_response[:slug]).to eq('custom_fetch_order_status')
        expect(json_response[:param_schema]).to eq([
                                                     { name: 'order_id', type: 'string', description: 'The order ID', required: true }
                                                   ])
      end

      it 'returns email verification as not required by default' do
        post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
             params: valid_attributes, headers: admin.create_new_auth_token, as: :json

        expect(json_response[:settings]).to eq({ requires_email_verification: false })
      end

      it 'creates a tool that requires email verification' do
        attributes = valid_attributes.deep_merge(custom_tool: { settings: { requires_email_verification: true } })

        post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
             params: attributes, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(json_response[:settings]).to eq({ requires_email_verification: true })
        expect(Cosmos::CustomTool.last.requires_email_verification?).to be(true)
      end

      it 'rejects a setting it does not know' do
        attributes = valid_attributes.deep_merge(custom_tool: { settings: { require_email_verification: true } })

        expect do
          post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
               params: attributes, headers: admin.create_new_auth_token, as: :json
        end.not_to change(Cosmos::CustomTool, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(json_response[:error]).to eq('Settings has unknown settings: require_email_verification')
      end

      it 'rejects settings that are not an object' do
        attributes = valid_attributes.deep_merge(custom_tool: { settings: 'requires_email_verification' })

        post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
             params: attributes, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(json_response[:error]).to eq('Settings must be an object')
      end

      it 'rejects a setting that is not a boolean' do
        attributes = valid_attributes.deep_merge(custom_tool: { settings: { requires_email_verification: 'yes' } })

        post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
             params: attributes, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'rejects a setting with a nested value instead of saving it as off' do
        [{}, [true], { on: true }].each do |value|
          attributes = valid_attributes.deep_merge(custom_tool: { settings: { requires_email_verification: value } })

          expect do
            post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
                 params: attributes, headers: admin.create_new_auth_token, as: :json
          end.not_to change(Cosmos::CustomTool, :count)

          expect(response).to have_http_status(:unprocessable_entity)
          expect(json_response[:error]).to eq('Settings values must be true or false')
        end
      end

      it 'rejects a parameter with a nested value or an unknown field instead of dropping it' do
        email_param = { name: 'email', type: 'string', description: 'Customer email' }

        [{ source: {} }, { source: ['verified.email'] }, { required: {} }, { soruce: 'verified.email' }].each do |field|
          attributes = valid_attributes.deep_merge(custom_tool: { param_schema: [email_param.merge(field)] })

          expect do
            post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
                 params: attributes, headers: admin.create_new_auth_token, as: :json
          end.not_to change(Cosmos::CustomTool, :count)

          expect(response).to have_http_status(:unprocessable_entity)
          expect(json_response[:error]).to eq('Param schema must list parameters with known fields and plain values')
        end
      end

      it 'saves a parameter that takes the verified email' do
        attributes = valid_attributes.deep_merge(custom_tool: { param_schema: [
                                                   { name: 'email', type: 'string', description: 'Customer email', source: 'verified.email' }
                                                 ] })

        post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
             params: attributes, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(Cosmos::CustomTool.last.verified_email_param).to eq('email')
      end

      context 'with invalid parameters' do
        let(:invalid_attributes) do
          {
            custom_tool: {
              title: '',
              endpoint_url: ''
            }
          }
        end

        it 'returns unprocessable entity status' do
          post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
               params: invalid_attributes,
               headers: admin.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:unprocessable_entity)
        end
      end

      context 'with invalid endpoint URL' do
        let(:invalid_url_attributes) do
          {
            custom_tool: {
              title: 'Test Tool',
              endpoint_url: 'http://localhost/api',
              http_method: 'GET'
            }
          }
        end

        it 'returns unprocessable entity status' do
          post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
               params: invalid_url_attributes,
               headers: admin.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:unprocessable_entity)
        end
      end

      it 'creates a custom tool with static headers' do
        post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
             params: valid_attributes.deep_merge(custom_tool: { headers: { 'X-Tenant-Id' => 'acme' } }),
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(Cosmos::CustomTool.find(json_response[:id]).headers).to eq('X-Tenant-Id' => 'acme')
      end

      it 'accepts an empty headers object' do
        post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
             params: valid_attributes.deep_merge(custom_tool: { headers: {} }),
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
      end

      it 'rejects headers that are not an object' do
        [['X-Tenant-Id'], 'X-Tenant-Id: acme', nil].each do |headers|
          post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
               params: valid_attributes.deep_merge(custom_tool: { headers: headers }),
               headers: admin.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:unprocessable_entity), "expected #{headers.inspect} to be rejected"
          expect(json_response[:error]).to eq('Headers must be an object of header names and values')
        end
        expect(account.cosmos_custom_tools.count).to eq(0)
      end

      it 'rejects invalid headers' do
        post "/api/v1/accounts/#{account.id}/cosmos/custom_tools",
             params: valid_attributes.deep_merge(custom_tool: { headers: { 'Host' => 'internal.example.com' } }),
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/cosmos/custom_tools/test with headers' do
    before { allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34']) }

    it 'sends the custom headers with the test request' do
      stub_request(:get, 'https://api.example.com/health')
        .with(headers: { 'cal-api-version' => '2024-08-13' })
        .to_return(status: 200, body: 'ok')

      post "/api/v1/accounts/#{account.id}/cosmos/custom_tools/test",
           params: { custom_tool: { endpoint_url: 'https://api.example.com/health', http_method: 'GET',
                                    headers: { 'cal-api-version' => '2024-08-13' } } },
           headers: admin.create_new_auth_token,
           as: :json

      expect(response).to have_http_status(:success)
      expect(WebMock).to have_requested(:get, 'https://api.example.com/health')
        .with(headers: { 'cal-api-version' => '2024-08-13' })
    end

    it 'rejects reserved headers without sending the request' do
      post "/api/v1/accounts/#{account.id}/cosmos/custom_tools/test",
           params: { custom_tool: { endpoint_url: 'https://api.example.com/health', http_method: 'GET',
                                    headers: { 'Host' => 'internal.example.com' } } },
           headers: admin.create_new_auth_token,
           as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json_response[:error]).to include('Host')
      expect(WebMock).not_to have_requested(:any, /.*/)
    end

    it 'rejects invalid auth config without sending the request' do
      post "/api/v1/accounts/#{account.id}/cosmos/custom_tools/test",
           params: { custom_tool: { endpoint_url: 'https://api.example.com/health', http_method: 'GET',
                                    auth_type: 'api_key', auth_config: { name: 'Content-Type', key: 'secret' } } },
           headers: admin.create_new_auth_token,
           as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json_response[:error]).to include('Content-Type')
      expect(WebMock).not_to have_requested(:any, /.*/)
    end
  end

  describe 'PATCH /api/v1/accounts/{account.id}/cosmos/custom_tools/{id}' do
    let(:custom_tool) { create(:cosmos_custom_tool, account: account) }
    let(:update_attributes) do
      {
        custom_tool: {
          title: 'Updated Tool Title',
          enabled: false
        }
      }
    end

    context 'when it is an un-authenticated user' do
      it 'returns unauthorized status' do
        patch "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}",
              params: update_attributes
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an agent' do
      it 'returns unauthorized status' do
        patch "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}",
              params: update_attributes,
              headers: agent.create_new_auth_token
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an admin' do
      it 'updates the custom tool and returns success status' do
        patch "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}",
              params: update_attributes,
              headers: admin.create_new_auth_token,
              as: :json

        expect(response).to have_http_status(:success)
        expect(json_response[:title]).to eq('Updated Tool Title')
        expect(json_response[:enabled]).to be(false)
        expect(custom_tool.reload.enabled).to be(false)
      end

      it 'returns the stored setting for a tool with a verified email parameter' do
        custom_tool.update!(param_schema: [{ 'name' => 'email', 'type' => 'string', 'description' => 'Email', 'source' => 'verified.email' }])

        get "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}",
            headers: admin.create_new_auth_token, as: :json

        expect(custom_tool.reload.requires_email_verification?).to be(true)
        expect(json_response[:settings]).to eq({ requires_email_verification: false })
      end

      it 'turns email verification on and off' do
        tool_url = "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}"

        patch tool_url, params: { custom_tool: { settings: { requires_email_verification: true } } }, headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:success)
        expect(custom_tool.reload.requires_email_verification?).to be(true)

        patch tool_url, params: { custom_tool: { settings: { requires_email_verification: false } } }, headers: admin.create_new_auth_token, as: :json
        expect(custom_tool.reload.requires_email_verification?).to be(false)
      end

      it 'keeps email verification on when another field is updated' do
        custom_tool.update!(settings: { 'requires_email_verification' => true })

        patch "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}",
              params: update_attributes, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:success)
        expect(custom_tool.reload.requires_email_verification?).to be(true)
      end

      it 'rejects an update with a setting it does not know and changes nothing' do
        custom_tool.update!(settings: { 'requires_email_verification' => true })

        patch "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}",
              params: { custom_tool: { title: 'Renamed', settings: { unknown_key: true } } }, headers: admin.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(json_response[:error]).to eq('Settings has unknown settings: unknown_key')
        expect(custom_tool.reload).to have_attributes(title: custom_tool.title, requires_email_verification?: true)
        expect(custom_tool.title).not_to eq('Renamed')
      end

      it 'keeps email verification on when settings are sent empty' do
        custom_tool.update!(settings: { 'requires_email_verification' => true })

        patch "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}",
              params: { custom_tool: { title: 'Renamed', settings: {} } }, headers: admin.create_new_auth_token, as: :json

        expect(custom_tool.reload).to have_attributes(title: 'Renamed', requires_email_verification?: true)
      end

      context 'with invalid parameters' do
        let(:invalid_attributes) do
          {
            custom_tool: {
              title: ''
            }
          }
        end

        it 'returns unprocessable entity status' do
          patch "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}",
                params: invalid_attributes,
                headers: admin.create_new_auth_token,
                as: :json

          expect(response).to have_http_status(:unprocessable_entity)
        end
      end
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/cosmos/custom_tools/{id}' do
    let!(:custom_tool) { create(:cosmos_custom_tool, account: account) }

    context 'when it is an un-authenticated user' do
      it 'returns unauthorized status' do
        delete "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an agent' do
      it 'returns unauthorized status' do
        delete "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}",
               headers: agent.create_new_auth_token
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an admin' do
      it 'deletes the custom tool and returns no content status' do
        expect do
          delete "/api/v1/accounts/#{account.id}/cosmos/custom_tools/#{custom_tool.id}",
                 headers: admin.create_new_auth_token
        end.to change(Cosmos::CustomTool, :count).by(-1)

        expect(response).to have_http_status(:no_content)
      end

      context 'when custom tool does not exist' do
        it 'returns not found status' do
          delete "/api/v1/accounts/#{account.id}/cosmos/custom_tools/999999",
                 headers: admin.create_new_auth_token

          expect(response).to have_http_status(:not_found)
        end
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/cosmos/custom_tools/test' do
    let(:test_url) { "/api/v1/accounts/#{account.id}/cosmos/custom_tools/test" }

    before do
      allow(SafeFetch).to receive(:fetch).and_yield(Struct.new(:tempfile).new(StringIO.new('{"ok":true}')))
    end

    it 'calls an allowed endpoint and returns its body' do
      post test_url, params: { custom_tool: { endpoint_url: 'https://api.example.com/status' } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(json_response[:body]).to eq('{"ok":true}')
    end

    it 'refuses an endpoint a saved tool could not use, without calling it' do
      post test_url, params: { custom_tool: { endpoint_url: 'http://api.example.com/status' } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(json_response[:error]).to include('HTTPS')
      expect(SafeFetch).not_to have_received(:fetch)
    end
  end
end
