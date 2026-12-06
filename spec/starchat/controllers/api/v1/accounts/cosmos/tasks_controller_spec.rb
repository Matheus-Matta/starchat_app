require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Cosmos::TasksController', type: :request do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:tasks_url) { "/api/v1/accounts/#{account.id}/cosmos/tasks" }
  let(:provider_url) { 'https://api.openai.com/v1/responses' }
  let(:provider_response) do
    {
      status: 200,
      body: {
        id: 'resp_1',
        object: 'response',
        model: 'gpt-4.1-mini',
        status: 'completed',
        output: [{ type: 'message', role: 'assistant', content: [{ type: 'output_text', text: 'Generated text' }] }],
        usage: { input_tokens: 10, output_tokens: 3, total_tokens: 13 }
      }.to_json,
      headers: { 'Content-Type' => 'application/json' }
    }
  end
  let(:provider_request) { stub_request(:post, provider_url).to_return(provider_response) }

  before do
    account.enable_features!('cosmos_tasks')
    create(:installation_config, name: 'COSMOS_OPEN_AI_API_KEY', value: 'test-key')
    provider_request
  end

  describe 'POST /summarize' do
    it 'summarizes a conversation in an inbox the agent belongs to' do
      create(:inbox_member, inbox: inbox, user: agent)

      post "#{tasks_url}/summarize", params: { conversation_display_id: conversation.display_id }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['message']).to eq('Generated text')
    end

    it 'refuses a conversation in an inbox the agent does not belong to' do
      post "#{tasks_url}/summarize", params: { conversation_display_id: conversation.display_id }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      expect(provider_request).not_to have_been_requested
    end

    it 'returns not found instead of failing when the conversation does not exist' do
      admin = create(:user, account: account, role: :administrator)

      post "#{tasks_url}/summarize", params: { conversation_display_id: 0 }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'requires a conversation' do
      post "#{tasks_url}/summarize", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST /rewrite' do
    it 'rewrites a draft without a conversation' do
      post "#{tasks_url}/rewrite", params: { content: 'hello', operation: 'friendly' }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['message']).to eq('Generated text')
    end

    [nil, '  ', { text: 'Hello' }, ['Hello']].each do |content|
      it "rejects an invalid draft (#{content.inspect}) before calling AI" do
        post "#{tasks_url}/rewrite", params: { content: content, operation: 'friendly' }, headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:unprocessable_content)
        expect(provider_request).not_to have_been_requested
      end
    end

    it 'refuses an operation that does not exist' do
      post "#{tasks_url}/rewrite", params: { content: 'hello', operation: 'destroy' }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(provider_request).not_to have_been_requested
    end

    it 'refuses a conversation the agent cannot open as context' do
      post "#{tasks_url}/rewrite", params: { content: 'hello', operation: 'improve', conversation_display_id: conversation.display_id },
                                   headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'provider errors' do
    it 'returns a safe error when the model provider rejects the configured key' do
      rejected_request = stub_request(:post, provider_url)
                         .with(headers: { 'Authorization' => 'Bearer test-key' })
                         .to_return(
                           status: 401,
                           body: { error: { message: 'Provider credential diagnostics', type: 'invalid_request_error' } }.to_json,
                           headers: { 'Content-Type' => 'application/json' }
                         )

      post "#{tasks_url}/rewrite", params: { content: 'Hello', operation: 'friendly' }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to eq('error' => I18n.t('cosmos.task_failed'))
      expect(rejected_request).to have_been_requested.once
    end

    it 'recovers after a transient rate limit and records usage once' do
      rate_limited = {
        status: 429,
        body: { error: { message: 'Rate limit exceeded' } }.to_json,
        headers: { 'Content-Type' => 'application/json' }
      }
      retried_request = stub_request(:post, provider_url).to_return(rate_limited, provider_response)

      post "#{tasks_url}/rewrite", params: { content: 'Hello', operation: 'friendly' }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['message']).to eq('Generated text')
      expect(retried_request).to have_been_requested.twice
      expect(account.llm_usage_records.pluck(:feature, :input_tokens, :output_tokens)).to eq([['friendly', 10, 3]])
    end
  end

  describe 'POST /follow_up' do
    it 'rejects a scalar context without calling the service' do
      post "#{tasks_url}/follow_up", params: { follow_up_context: 'invalid', message: 'Shorter' }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(provider_request).not_to have_been_requested
    end
  end

  describe 'custom role access' do
    let(:account) { create(:account) }
    let(:agent) { create(:user, account: account, role: :agent) }
    let(:conversation) { create(:conversation, account: account) }
    let(:custom_role) { create(:custom_role, account: account, permissions: ['conversation_participating_manage']) }

    before do
      create(:inbox_member, inbox: conversation.inbox, user: agent)
      agent.account_users.find_by!(account: account).update!(custom_role: custom_role)
    end

    %w[summarize reply_suggestion rewrite follow_up].each do |action|
      it "rejects #{action} when the custom role excludes the conversation" do
        post "/api/v1/accounts/#{account.id}/cosmos/tasks/#{action}",
             params: { conversation_display_id: conversation.display_id, content: 'Draft', operation: 'improve' },
             headers: agent.create_new_auth_token, as: :json

        expect(response).to have_http_status(:not_found)
      end
    end

    it 'allows a conversation assigned to the agent' do
      conversation.update!(assignee: agent)
      service = instance_double(Cosmos::SummaryService, perform: { message: 'Allowed result' })
      expect(Cosmos::SummaryService).to receive(:new).and_return(service)
      post "/api/v1/accounts/#{account.id}/cosmos/tasks/summarize",
           params: { conversation_display_id: conversation.display_id }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
    end
  end
end
