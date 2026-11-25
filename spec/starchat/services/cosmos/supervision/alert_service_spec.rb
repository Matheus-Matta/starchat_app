require 'rails_helper'

RSpec.describe Cosmos::Supervision::AlertService do
  let(:account) { create(:account) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent, name: 'Bruno') }
  let(:assistant) { create(:cosmos_assistant, account: account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:message) do
    create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :outgoing,
                     sender: agent, content: 'It arrives tomorrow, guaranteed!')
  end
  let(:review) do
    { violations: [{ rule: 'Never promise a delivery date', explanation: 'Promised tomorrow' }],
      better_reply: 'Let me check the delivery estimate for you.' }
  end

  def perform(for_message = message)
    described_class.new(message: for_message, assistant: assistant, review: review).perform
  end

  it 'writes the alert in the admin supervision thread in Copilot' do
    perform

    thread = admin.copilot_threads.type_supervision.sole
    content = thread.copilot_messages.sole.message['content']
    expect(thread.assistant).to eq(assistant)
    expect(content).to include('Bruno', "##{conversation.display_id}", 'It arrives tomorrow',
                               '**Never promise a delivery date**: Promised tomorrow', 'Let me check the delivery estimate')
  end

  it 'keeps every alert of the admin in the same thread' do
    perform
    perform

    expect(admin.copilot_threads.type_supervision.count).to eq(1)
    expect(admin.copilot_threads.type_supervision.sole.copilot_messages.count).to eq(2)
  end

  it 'notifies the admin about the conversation' do
    perform

    notification = admin.notifications.sole
    expect(notification).to have_attributes(notification_type: 'cosmos_supervision_alert', primary_actor: conversation, secondary_actor: agent)
  end

  it 'carries what the dashboard needs to warn the admin on screen at once' do
    perform

    details = admin.copilot_threads.type_supervision.sole.copilot_messages.sole.message['supervision']
    expect(details).to eq('conversation_id' => conversation.display_id, 'agent_name' => 'Bruno', 'popup' => true)
  end

  it 'turns the on-screen warning and the bell off separately' do
    assistant.update!(config: { supervision_popup: false, supervision_bell: false })

    perform

    expect(admin.copilot_threads.type_supervision.sole.copilot_messages.sole.message.dig('supervision', 'popup')).to be(false)
    expect(admin.notifications).to be_empty
  end

  it 'does not warn an admin about their own message' do
    own_message = create(:message, account: account, conversation: conversation, inbox: conversation.inbox, message_type: :outgoing,
                                   sender: admin, content: 'It arrives tomorrow!')

    perform(own_message)

    expect(admin.copilot_threads).to be_empty
    expect(admin.notifications).to be_empty
  end
end
