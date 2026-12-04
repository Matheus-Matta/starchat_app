require 'rails_helper'

RSpec.describe Cosmos::Copilot::ChatService do
  let(:account) { create(:account, custom_attributes: { plan_name: 'startups' }) }
  let(:user) { create(:user, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:assistant) { create(:cosmos_assistant, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let(:mock_openai_client) { instance_double(OpenAI::Client) }
  let(:copilot_thread) { create(:cosmos_copilot_thread, account: account, user: user) }
  let!(:copilot_message) do
    create(
      :cosmos_copilot_message, account: account, copilot_thread: copilot_thread
    )
  end
  let(:previous_history) { [{ role: copilot_message.message_type, content: copilot_message.message['content'] }] }

  let(:config) do
    { user_id: user.id, copilot_thread_id: copilot_thread.id, conversation_id: conversation.display_id }
  end

  let(:mock_chat) { instance_double(RubyLLM::Chat) }
  let(:mock_message) { instance_double(RubyLLM::Message, content: '{ "content": "Hey" }') }

  before do
    create(:installation_config, name: 'COSMOS_OPEN_AI_API_KEY', value: 'test-key')
    create(:installation_config, name: 'COSMOS_OPEN_AI_ENDPOINT', value: 'https://api.openai.com/')
    allow(OpenAI::Client).to receive(:new).and_return(mock_openai_client)

    allow(RubyLLM).to receive(:chat).and_return(mock_chat)
    allow(mock_chat).to receive(:with_temperature).and_return(mock_chat)
    allow(mock_chat).to receive(:with_thinking).and_return(mock_chat)
    allow(mock_chat).to receive(:with_provider_options).and_return(mock_chat)
    allow(mock_chat).to receive(:with_tools).and_return(mock_chat)
    allow(mock_chat).to receive(:with_instructions).and_return(mock_chat)
    allow(mock_chat).to receive(:add_message).and_return(mock_chat)
    allow(mock_chat).to receive(:after_message).and_return(mock_chat)
    allow(mock_chat).to receive(:before_tool_call).and_return(mock_chat)
    allow(mock_chat).to receive(:after_tool_result).and_return(mock_chat)
    allow(mock_chat).to receive(:messages).and_return([])
    allow(mock_chat).to receive(:ask).and_return(mock_message)

    allow(Llm::Config).to receive(:initialize!)
  end

  describe '#initialize' do
    it 'sets up the service with correct instance variables' do
      service = described_class.new(assistant, config)

      expect(service.assistant).to eq(assistant)
      expect(service.account).to eq(account)
      expect(service.user).to eq(user)
      expect(service.copilot_thread).to eq(copilot_thread)
      expect(service.previous_history).to eq(previous_history)
    end

    it 'gives the tools the user so they can check access' do
      expect(Cosmos::Tools::Copilot::GetConversationService).to receive(:new).with(assistant, user: user).and_call_original

      described_class.new(assistant, config)
    end

    it 'builds messages with system message and account context' do
      service = described_class.new(assistant, config)
      messages = service.messages

      expect(messages.first[:role]).to eq('system')
      expect(messages.second[:role]).to eq('system')
      expect(messages.second[:content]).to include(account.id.to_s)
    end

    it 'uses the account model ahead of the Copilot default and installation model' do
      InstallationConfig.find_or_initialize_by(name: 'COSMOS_OPEN_AI_MODEL').update!(value: 'gpt-6-luna')
      account.update!(cosmos_models: { 'copilot' => 'gpt-5-mini' })

      expect(described_class.new(assistant, config).model).to eq('gpt-5-mini')
    end

    it 'initializes OpenAI client with configured endpoint' do
      expect(OpenAI::Client).to receive(:new).with(
        access_token: 'test-key',
        uri_base: 'https://api.openai.com/',
        log_errors: Rails.env.development?
      )

      described_class.new(assistant, config)
    end

    context 'when COSMOS_OPEN_AI_ENDPOINT is not configured' do
      before do
        InstallationConfig.find_by(name: 'COSMOS_OPEN_AI_ENDPOINT')&.destroy
      end

      it 'uses default OpenAI endpoint' do
        expect(OpenAI::Client).to receive(:new).with(
          access_token: 'test-key',
          uri_base: 'https://api.openai.com/',
          log_errors: Rails.env.development?
        )

        described_class.new(assistant, config)
      end
    end

    context 'when custom endpoint is configured' do
      before do
        InstallationConfig.find_by(name: 'COSMOS_OPEN_AI_ENDPOINT').update!(value: 'https://custom.azure.com/')
      end

      it 'uses custom endpoint for OpenAI client' do
        expect(OpenAI::Client).to receive(:new).with(
          access_token: 'test-key',
          uri_base: 'https://custom.azure.com/',
          log_errors: Rails.env.development?
        )

        described_class.new(assistant, config)
      end
    end
  end

  describe '#generate_response' do
    let(:service) { described_class.new(assistant, config) }

    it 'uses the Copilot default ahead of the installation model' do
      InstallationConfig.find_or_initialize_by(name: 'COSMOS_OPEN_AI_MODEL').update!(value: 'gpt-6-luna')

      expect(RubyLLM).to receive(:chat).with(model: 'gpt-5.2', context: anything, protocol: :responses).and_return(mock_chat)

      service.generate_response('Hello')
    end

    it 'uses the copilot feature model' do
      account.update!(cosmos_models: { 'copilot' => 'gpt-5.2' })

      expect(RubyLLM).to receive(:chat).with(hash_including(model: 'gpt-5.2', protocol: :responses)).and_return(mock_chat)
      expect(mock_chat).to receive(:with_thinking).with(effort: :none).and_return(mock_chat)
      expect(mock_chat).to receive(:with_provider_options).with(
        text: { format: { type: 'json_schema', name: 'copilot_response', schema: { type: 'object', additionalProperties: true }, strict: false } }
      ).and_return(mock_chat)

      described_class.new(assistant, config).generate_response('Hello')
    end

    it 'adds user input to messages when there is no thread holding it' do
      service = described_class.new(assistant, config.except(:copilot_thread_id))

      expect do
        service.generate_response('Hello')
      end.to(change { service.messages.count }.by(1))

      last_user_message = service.messages.reverse.find { |m| m[:role] == 'user' }
      expect(last_user_message[:content]).to eq('Hello')
    end

    it 'does not repeat the user input already in the thread history' do
      expect do
        service.generate_response('This is a test message')
      end.not_to(change { service.messages.count })
    end

    it 'does not add user input to messages when blank' do
      expect do
        service.generate_response('')
      end.not_to(change { service.messages.count })
    end

    it 'returns the response from request_chat_completion' do
      expect(service.generate_response('Hello')).to eq({ 'content' => 'Hey' })
    end
  end

  describe '#setup_user' do
    it 'sets user when user_id is present in config' do
      service = described_class.new(assistant, { user_id: user.id })
      expect(service.user).to eq(user)
    end

    it 'does not set user when user_id is not present in config' do
      service = described_class.new(assistant, {})
      expect(service.user).to be_nil
    end
  end

  describe '#setup_message_history' do
    context 'when copilot_thread_id is present' do
      it 'finds the copilot thread and sets previous history from it' do
        service = described_class.new(assistant, { copilot_thread_id: copilot_thread.id })

        expect(service.copilot_thread).to eq(copilot_thread)
        expect(service.previous_history).to eq previous_history
      end
    end

    context 'when copilot_thread_id is not present' do
      it 'uses previous_history from config if present' do
        custom_history = [{ role: 'user', content: 'Custom message' }]
        service = described_class.new(assistant, { previous_history: custom_history })

        expect(service.copilot_thread).to be_nil
        expect(service.previous_history).to eq(custom_history)
      end

      it 'uses empty array if previous_history is not present in config' do
        service = described_class.new(assistant, {})

        expect(service.copilot_thread).to be_nil
        expect(service.previous_history).to eq([])
      end
    end
  end

  describe '#build_messages' do
    it 'includes system message and account context' do
      service = described_class.new(assistant, {})
      messages = service.messages

      expect(messages.first[:role]).to eq('system')
      expect(messages.second[:role]).to eq('system')
      expect(messages.second[:content]).to include(account.id.to_s)
    end

    it 'includes previous history when present' do
      custom_history = [{ role: 'user', content: 'Custom message' }]
      service = described_class.new(assistant, { previous_history: custom_history })
      messages = service.messages

      expect(messages.count).to be >= 3
      expect(messages.any? { |m| m[:content] == 'Custom message' }).to be true
    end

    it 'includes current viewing history when conversation_id is present' do
      create(:inbox_member, user: user, inbox: inbox)
      service = described_class.new(assistant, { user_id: user.id, conversation_id: conversation.display_id })
      messages = service.messages

      viewing_history = messages.find { |m| m[:content].include?('You are currently viewing the conversation') }
      expect(viewing_history).not_to be_nil
      expect(viewing_history[:content]).to include(conversation.display_id.to_s)
      expect(viewing_history[:content]).to include(contact.id.to_s)
    end

    it 'omits current viewing history when the user cannot access the conversation' do
      service = described_class.new(assistant, { user_id: user.id, conversation_id: conversation.display_id })
      messages = service.messages

      expect(messages.any? { |m| m[:content].include?('You are currently viewing the conversation') }).to be false
    end

    it 'omits current viewing history when no user is set' do
      service = described_class.new(assistant, { conversation_id: conversation.display_id })
      messages = service.messages

      expect(messages.any? { |m| m[:content].include?('You are currently viewing the conversation') }).to be false
    end

    it 'omits current viewing history for a conversation in another account' do
      other_account = create(:account)
      other_conversation = create(:conversation, account: other_account)

      service = described_class.new(assistant, { user_id: user.id, conversation_id: other_conversation.display_id })

      expect(service.messages.any? { |m| m[:content].include?('You are currently viewing the conversation') }).to be false
    end

    it 'omits current viewing history when an administrator has a limited custom role' do
      create(:inbox_member, user: user, inbox: inbox)
      custom_role = create(:custom_role, account: account, permissions: ['conversation_participating_manage'])
      AccountUser.find_by(user: user, account: account).update!(role: :administrator, custom_role: custom_role)

      service = described_class.new(assistant, { user_id: user.id, conversation_id: conversation.display_id })

      expect(service.messages.any? { |m| m[:content].include?('You are currently viewing the conversation') }).to be false
    end

    it 'omits current viewing history for an agent bot conversation when the user can only manage unassigned conversations' do
      create(:inbox_member, user: user, inbox: inbox)
      custom_role = create(:custom_role, account: account, permissions: ['conversation_unassigned_manage'])
      AccountUser.find_by!(user: user, account: account).update!(role: :agent, custom_role: custom_role)
      conversation.update!(ai_assignee: create(:agent_bot, account: account))

      service = described_class.new(assistant, { user_id: user.id, conversation_id: conversation.display_id })

      expect(service.messages.any? { |m| m[:content].include?('You are currently viewing the conversation') }).to be false
    end

    it 'includes current viewing history when the user has team access' do
      team = create(:team, account: account)
      create(:team_member, team: team, user: user)
      conversation.update!(team: team)

      service = described_class.new(assistant, { user_id: user.id, conversation_id: conversation.display_id })

      expect(service.messages.any? { |m| m[:content].include?('You are currently viewing the conversation') }).to be true
    end
  end

  describe '#persist_message' do
    context 'when copilot_thread is present' do
      it 'creates a copilot message' do
        expect do
          described_class.new(assistant, { copilot_thread_id: copilot_thread.id }).generate_response('Hello')
        end.to change(CopilotMessage, :count).by(1)

        last_message = CopilotMessage.last
        expect(last_message.message_type).to eq('assistant')
        expect(last_message.message['content']).to eq('Hey')
      end
    end

    context 'when copilot_thread is not present' do
      it 'does not create a copilot message' do
        expect do
          described_class.new(assistant, {}).generate_response('Hello')
        end.not_to(change(CopilotMessage, :count))
      end
    end
  end
end
