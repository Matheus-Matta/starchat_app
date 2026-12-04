require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Cosmos::CopilotThreads', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  def json_response
    JSON.parse(response.body, symbolize_names: true)
  end

  describe 'GET /api/v1/accounts/{account.id}/cosmos/copilot_threads' do
    context 'when it is an un-authenticated user' do
      it 'does not fetch copilot threads' do
        get "/api/v1/accounts/#{account.id}/cosmos/copilot_threads",
            as: :json
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      it 'fetches copilot threads for the current user' do
        # Create threads for the current agent
        create_list(:cosmos_copilot_thread, 3, account: account, user: agent)
        # Create threads for another user (should not be included)
        create_list(:cosmos_copilot_thread, 2, account: account, user: admin)

        get "/api/v1/accounts/#{account.id}/cosmos/copilot_threads",
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(json_response[:payload].length).to eq(3)
        expect(json_response[:meta]).to eq(total_count: 3, page: 1)

        expect(json_response[:payload].map { |thread| thread[:user][:id] }.uniq).to eq([agent.id])
      end

      it 'keeps supervision and automatic suggestion threads out of the chat history' do
        assistant = create(:cosmos_assistant, account: account)
        chat = create(:cosmos_copilot_thread, account: account, user: admin, assistant: assistant)
        supervision = create(:cosmos_copilot_thread, account: account, user: admin, assistant: assistant, thread_type: :supervision)
        create(:cosmos_copilot_thread, account: account, user: admin, assistant: assistant, thread_type: :reply_suggestion)

        get "/api/v1/accounts/#{account.id}/cosmos/copilot_threads", headers: admin.create_new_auth_token, as: :json
        expect(json_response[:payload].pluck(:id)).to eq([chat.id])

        get "/api/v1/accounts/#{account.id}/cosmos/copilot_threads",
            params: { thread_type: 'supervision', assistant_id: assistant.id }, headers: admin.create_new_auth_token
        expect(json_response[:payload].pluck(:id, :thread_type)).to eq([[supervision.id, 'supervision']])
      end

      it 'returns threads in descending order of creation' do
        threads = create_list(:cosmos_copilot_thread, 3, account: account, user: agent)

        get "/api/v1/accounts/#{account.id}/cosmos/copilot_threads",
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(json_response[:payload].pluck(:id)).to eq(threads.reverse.pluck(:id))
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/cosmos/copilot_threads' do
    let(:assistant) { create(:cosmos_assistant, account: account) }
    let(:valid_params) { { message: 'Hello, how can you help me?', assistant_id: assistant.id, conversation_id: conversation.display_id } }

    context 'when it is an un-authenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/cosmos/copilot_threads",
             params: valid_params,
             as: :json

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      context 'with invalid params' do
        it 'returns error when message is blank' do
          post "/api/v1/accounts/#{account.id}/cosmos/copilot_threads",
               params: { message: '', assistant_id: assistant.id },
               headers: agent.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:unprocessable_entity)
          expect(json_response[:error]).to eq('Message is required')
        end

        it 'returns error when assistant_id is invalid' do
          post "/api/v1/accounts/#{account.id}/cosmos/copilot_threads",
               params: { message: 'Hello', assistant_id: 0 },
               headers: agent.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:not_found)
        end
      end

      context 'with valid params' do
        it 'returns error when usage limit is exceeded' do
          account.limits = { cosmos_responses: 2 }
          account.custom_attributes = { cosmos_responses_usage: 2 }
          account.save!

          post "/api/v1/accounts/#{account.id}/cosmos/copilot_threads",
               params: valid_params,
               headers: agent.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:success)

          expect(CopilotMessage.last.message['content']).to eq(
            'You are out of Copilot credits. You can buy more credits from the billing section.'
          )
        end

        it 'creates a new copilot thread with initial message' do
          account.limits = { cosmos_responses: 2 }
          account.custom_attributes = { cosmos_responses_usage: 0 }
          account.save!

          expect do
            post "/api/v1/accounts/#{account.id}/cosmos/copilot_threads",
                 params: valid_params,
                 headers: agent.create_new_auth_token,
                 as: :json
          end.to change(CopilotThread, :count).by(1)
             .and change(CopilotMessage, :count).by(1)

          expect(response).to have_http_status(:success)

          thread = CopilotThread.last
          expect(thread.title).to eq(valid_params[:message])
          expect(thread.user_id).to eq(agent.id)
          expect(thread.assistant_id).to eq(assistant.id)

          message = thread.copilot_messages.last
          expect(message.message).to eq({ 'content' => valid_params[:message] })

          expect(Cosmos::Copilot::ResponseJob).to have_been_enqueued.with(
            assistant: assistant,
            conversation_id: valid_params[:conversation_id],
            user_id: agent.id,
            copilot_thread_id: thread.id,
            message: valid_params[:message]
          )
        end

        it 'truncates the thread title but stores the full message when the message exceeds 255 characters' do
          account.limits = { cosmos_responses: 2 }
          account.custom_attributes = { cosmos_responses_usage: 0 }
          account.save!

          long_message = 'a' * 300

          post "/api/v1/accounts/#{account.id}/cosmos/copilot_threads",
               params: { message: long_message, assistant_id: assistant.id, conversation_id: conversation.display_id },
               headers: agent.create_new_auth_token,
               as: :json

          expect(response).to have_http_status(:success)

          thread = CopilotThread.last
          expect(thread.title).to eq(long_message.truncate(255, omission: ''))

          message = thread.copilot_messages.last
          expect(message.message).to eq({ 'content' => long_message })
        end

        it 'enqueues the dedicated reply suggestion job' do
          account.limits = { cosmos_responses: 2 }
          account.custom_attributes = { cosmos_responses_usage: 0 }
          account.save!
          create(:inbox_member, user: agent, inbox: inbox)

          post "/api/v1/accounts/#{account.id}/cosmos/copilot_threads",
               params: valid_params.merge(request_type: 'reply_suggestion'),
               headers: agent.create_new_auth_token,
               as: :json

          thread = CopilotThread.last
          expect(Cosmos::Copilot::ReplySuggestionJob).to have_been_enqueued.with(
            assistant: assistant,
            conversation_id: valid_params[:conversation_id],
            user_id: agent.id,
            copilot_thread_id: thread.id
          )
        end

        it 'rejects an inaccessible reply suggestion before creating its thread' do
          account.limits = { cosmos_responses: 2 }
          account.custom_attributes = { cosmos_responses_usage: 0 }
          account.save!

          expect do
            post "/api/v1/accounts/#{account.id}/cosmos/copilot_threads",
                 params: valid_params.merge(request_type: 'reply_suggestion'),
                 headers: agent.create_new_auth_token,
                 as: :json
          end.not_to change(CopilotThread, :count)

          expect(response).to have_http_status(:not_found)
          expect(CopilotMessage.count).to be_zero
          expect(Cosmos::Copilot::ReplySuggestionJob).not_to have_been_enqueued
        end
      end
    end
  end
end
