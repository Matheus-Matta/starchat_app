require 'rails_helper'

describe CosmosListener do
  let(:listener) { described_class.instance }
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:user) { create(:user, account: account) }
  let(:assistant) { create(:cosmos_assistant, account: account, config: { feature_memory: true, feature_faq: true }) }

  describe '#conversation_resolved' do
    let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: user) }

    let(:event_name) { :conversation_resolved }
    let(:event) { Events::Base.new(event_name, Time.zone.now.change(usec: 0), conversation: conversation) }

    before do
      account.enable_features!('cosmos_integration')
      create(:cosmos_inbox, cosmos_assistant: assistant, inbox: inbox)
    end

    context 'when feature_memory is enabled' do
      before do
        assistant.config['feature_memory'] = true
        assistant.config['feature_faq'] = false
        assistant.save!
      end

      it 'queues the notes instead of calling the model inside the listener' do
        allow(Cosmos::Llm::ContactNotesService).to receive(:new)
        expect(Cosmos::Llm::ConversationFaqJob).not_to receive(:perform_later)

        expect { listener.conversation_resolved(event) }.to have_enqueued_job(Cosmos::Llm::ContactNotesJob).with(conversation, assistant)
        expect(Cosmos::Llm::ContactNotesService).not_to have_received(:new)
      end
    end

    context 'when feature_faq is enabled' do
      before do
        assistant.config['feature_faq'] = true
        assistant.config['feature_memory'] = false
        assistant.save!
      end

      it 'enqueues FAQ suggestion generation' do
        expect(Cosmos::Llm::ConversationFaqJob).to receive(:perform_later).with(conversation, assistant)
        expect(Cosmos::Llm::ContactNotesJob).not_to receive(:perform_later)

        listener.conversation_resolved(event)
      end
    end

    it 'records the resolution on an existing V2 outcome' do
      assistant.update!(config: {})
      outcome = create(
        :conversation_outcome,
        account: account,
        assistant: assistant,
        conversation: conversation,
        inbox: inbox,
        started_at: 10.minutes.ago
      )
      cosmos_reply = create(
        :message,
        account: account,
        inbox: inbox,
        conversation: conversation,
        sender: assistant,
        message_type: :outgoing,
        created_at: 5.minutes.ago.change(usec: 0)
      )

      listener.conversation_resolved(event)

      expect(outcome.reload).to have_attributes(
        cosmos_reply_count: 1,
        first_cosmos_reply_at: cosmos_reply.created_at,
        resolved_at: event.timestamp
      )
    end
  end

  describe '#message_updated' do
    let(:conversation) { create(:conversation, account: account, inbox: inbox) }
    let!(:outcome) do
      create(
        :conversation_outcome,
        account: account,
        assistant: assistant,
        conversation: conversation,
        inbox: inbox,
        started_at: 10.minutes.ago
      )
    end

    it 'records a submitted CSAT response' do
      message = create(
        :message,
        account: account,
        inbox: inbox,
        conversation: conversation,
        content_type: :input_csat,
        message_type: :outgoing,
        created_at: 5.minutes.ago
      )
      response = create(
        :csat_survey_response,
        account: account,
        conversation: conversation,
        contact: conversation.contact,
        message: message,
        rating: 5
      )
      event = Events::Base.new(:message_updated, Time.current, message: message)

      listener.message_updated(event)

      expect(outcome.reload).to have_attributes(
        csat_rating: 5,
        csat_received_at: response.created_at
      )
    end
  end
end
