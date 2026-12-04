require 'rails_helper'

RSpec.describe Message do
  let!(:conversation) { create(:conversation) }

  it 'updates first reply if the message is human and even if there are messages from cosmos' do
    cosmos_assistant = create(:cosmos_assistant, account: conversation.account)
    expect(conversation.first_reply_created_at).to be_nil

    ## There is a difference on how the time is stored in the database and how it is retrieved
    # This is because of the precision of the time stored in the database
    # In the test, we will check whether the time is within the range
    expect(conversation.waiting_since).to be_within(0.000001.seconds).of(conversation.created_at)

    create(:message, message_type: :outgoing, conversation: conversation, sender: cosmos_assistant)

    expect(conversation.first_reply_created_at).to be_nil
    expect(conversation.waiting_since).to be_within(0.000001.seconds).of(conversation.created_at)

    create(:message, message_type: :outgoing, conversation: conversation)

    expect(conversation.first_reply_created_at).not_to be_nil
    expect(conversation.waiting_since).to be_nil
  end

  describe 'anonymous caller replies' do
    let(:channel) { create(:channel_twilio_sms, :with_voice) }
    let(:contact_inbox) do
      create(:contact_inbox, inbox: channel.inbox, source_id: "anonymous:CA#{SecureRandom.hex(16)}")
    end
    let(:conversation) do
      create(:conversation, account: channel.account, inbox: channel.inbox, contact: contact_inbox.contact, contact_inbox: contact_inbox)
    end

    [:outgoing, :template].each do |message_type|
      it "rejects public #{message_type} messages" do
        message = build(:message, conversation: conversation, message_type: message_type)

        expect(message).not_to be_valid
        expect(message.errors[:base]).to include(I18n.t('errors.conversations.anonymous_caller_reply'))
      end
    end

    it 'allows private notes' do
      expect(build(:message, conversation: conversation, message_type: :outgoing, private: true)).to be_valid
    end

    it 'allows voice call messages' do
      expect(build(:message, conversation: conversation, message_type: :outgoing, content_type: :voice_call)).to be_valid
    end

    it 'allows incoming messages' do
      expect(build(:message, conversation: conversation, message_type: :incoming)).to be_valid
    end

    it 'allows public replies to numbered callers' do
      contact_inbox.update!(source_id: '+14157047320')

      expect(build(:message, conversation: conversation, message_type: :outgoing)).to be_valid
      expect(conversation.can_reply?).to be true
    end
  end

  describe 'translation flag' do
    let(:conversation) { create(:conversation, additional_attributes: { 'conversation_language' => 'fr' }) }
    let(:agent) { create(:user, account: conversation.account) }

    before do
      conversation.account.enable_features('auto_translate', 'cosmos_tasks')
      conversation.account.update!(auto_translate: true)
    end

    it 'marks templates and agent replies for the send job' do
      template = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, message_type: :template,
                                  content: 'Hello')
      reply = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, message_type: :outgoing,
                               sender: agent, content: 'Hello')

      expect([template, reply].map { |message| message.content_attributes['translation_pending'] }).to eq([true, true])
    end

    it 'leaves contact messages, private notes, bot replies, activity and forwarded replies alone' do
      incoming = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming,
                                  content: 'Bonjour')
      forwarded = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, message_type: :outgoing,
                                   sender: agent, content: 'Hello', content_attributes: { forwarded_message_id: incoming.id })
      note = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, message_type: :outgoing,
                              sender: agent, content: 'Hello', private: true)
      bot = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, message_type: :outgoing,
                             sender: create(:agent_bot, account: conversation.account), content: 'Hello')
      activity = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, message_type: :activity,
                                  content: 'Resolved')

      expect([incoming, note, bot, activity, forwarded].map { |message| message.content_attributes.key?('translation_pending') }).to eq([false] * 5)
    end

    it 'does nothing while auto translate is off for the account' do
      conversation.account.update!(auto_translate: false)
      reply = create(:message, account: conversation.account, inbox: conversation.inbox, conversation: conversation, message_type: :outgoing,
                               sender: agent, content: 'Hello')

      expect(reply.content_attributes).not_to have_key('translation_pending')
    end
  end
end
