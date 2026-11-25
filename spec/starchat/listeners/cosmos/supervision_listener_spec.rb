require 'rails_helper'

describe Cosmos::SupervisionListener do
  let(:listener) { described_class.instance }
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:assistant) do
    create(:cosmos_assistant, account: account, supervision_rules: ['Never promise a delivery date'],
                              config: { feature_supervision: true, feature_auto_reply_suggestion: true })
  end
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: agent, status: :open) }

  before do
    create(:cosmos_inbox, cosmos_assistant: assistant, inbox: inbox)
    # Cosmos answered first and handed the conversation to an agent.
    conversation.update!(status: :open)
  end

  def message_created(**attributes)
    message = create(:message, account: account, inbox: inbox, conversation: conversation, **attributes)
    listener.message_created(Events::Base.new(:message_created, Time.zone.now, message: message))
    message
  end

  describe 'supervision of agent messages' do
    it 'reviews a public message an agent sent' do
      expect { message_created(message_type: :outgoing, sender: agent, content: 'Arrives tomorrow!') }
        .to have_enqueued_job(Cosmos::Supervision::MessageReviewJob)
    end

    it 'leaves private notes, bot replies and customer messages out' do
      expect do
        message_created(message_type: :outgoing, sender: agent, content: 'note', private: true)
        message_created(message_type: :outgoing, sender: assistant, content: 'Hi from the bot')
        message_created(message_type: :incoming, sender: conversation.contact, content: 'Hello')
      end.not_to have_enqueued_job(Cosmos::Supervision::MessageReviewJob)
    end

    it 'reviews nothing while the assistant has no supervision rules' do
      assistant.update!(supervision_rules: [])
      inbox.reload

      expect { message_created(message_type: :outgoing, sender: agent, content: 'Hi') }
        .not_to have_enqueued_job(Cosmos::Supervision::MessageReviewJob)
    end
  end

  describe 'automatic reply suggestions' do
    it 'drafts a reply when the customer writes in a conversation an agent handles' do
      expect { message_created(message_type: :incoming, sender: conversation.contact, content: 'Hello') }
        .to have_enqueued_job(Cosmos::Supervision::AutoReplySuggestionJob)
    end

    it 'drafts nothing while the bot still handles the conversation' do
      conversation.update!(status: :pending)

      expect { message_created(message_type: :incoming, sender: conversation.contact, content: 'Hello') }
        .not_to have_enqueued_job(Cosmos::Supervision::AutoReplySuggestionJob)
    end

    it 'drafts nothing when the feature is off' do
      assistant.update!(config: { feature_auto_reply_suggestion: false })
      inbox.reload

      expect { message_created(message_type: :incoming, sender: conversation.contact, content: 'Hello') }
        .not_to have_enqueued_job(Cosmos::Supervision::AutoReplySuggestionJob)
    end
  end
end
