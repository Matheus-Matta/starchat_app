require 'rails_helper'

RSpec.describe Cosmos::Supervision::AutoReplySuggestionJob, type: :job do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:assistant) { create(:cosmos_assistant, account: account, config: { feature_auto_reply_suggestion: true }) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: agent, status: :open) }
  let(:message) { create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Hello') }

  before do
    create(:cosmos_inbox, cosmos_assistant: assistant, inbox: inbox)
    # Cosmos answered first and handed the conversation to an agent.
    conversation.update!(status: :open)
    OnlineStatusTracker.update_presence(account.id, 'User', agent.id)
    message
  end

  it 'drafts a reply for the assignee in an automatic suggestion thread' do
    expect { described_class.perform_now(message) }.to have_enqueued_job(Cosmos::Copilot::ReplySuggestionJob)

    thread = agent.copilot_threads.sole
    expect(thread).to have_attributes(thread_type: 'reply_suggestion', conversation: conversation, assistant: assistant)
  end

  it 'skips a message the customer already followed with another one' do
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Are you there?')

    expect { described_class.perform_now(message) }.not_to have_enqueued_job(Cosmos::Copilot::ReplySuggestionJob)
    expect(agent.copilot_threads).to be_empty
  end

  it 'uses message chronology when an older customer message arrives late' do
    older_message = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming,
                                     content: 'An older message', created_at: message.created_at - 1.minute)

    expect { described_class.perform_now(older_message) }.not_to have_enqueued_job(Cosmos::Copilot::ReplySuggestionJob)
    expect { described_class.perform_now(message) }.to have_enqueued_job(Cosmos::Copilot::ReplySuggestionJob)
    expect(agent.copilot_threads.sole.conversation).to eq(conversation)
  end

  it 'skips a conversation nobody is assigned to anymore' do
    conversation.update!(assignee: nil)

    expect { described_class.perform_now(message) }.not_to have_enqueued_job(Cosmos::Copilot::ReplySuggestionJob)
  end

  it 'skips when the account has no Cosmos credits left' do
    allow(message.inbox).to receive(:cosmos_active?).and_return(false)

    expect { described_class.perform_now(message) }.not_to have_enqueued_job(Cosmos::Copilot::ReplySuggestionJob)
  end
end
