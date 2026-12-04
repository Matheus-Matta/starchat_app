require 'rails_helper'

RSpec.describe AutomationRules::ConditionsFilterService do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:email_channel) { create(:channel_email, account: account) }
  let(:email_inbox) { create(:inbox, channel: email_channel, account: account) }
  let(:message) do
    create(:message, account: account, conversation: conversation, content: 'test text', inbox: conversation.inbox, message_type: :incoming)
  end
  let(:rule) { create(:automation_rule, account: account) }

  before do
    conversation = create(:conversation, account: account)
    conversation.contact.update(phone_number: '+918484828282', email: 'test@test.com')
    create(:conversation, account: account)
    create(:conversation, account: account)
  end

  describe '#perform' do
    context 'when conditions based on filter_operator equal_to' do
      before do
        rule.conditions = [{ 'values': ['open'], 'attribute_key': 'status', 'query_operator': nil, 'filter_operator': 'equal_to' }]
        rule.save
      end

      context 'when conditions in rule matches with object' do
        it 'will return true' do
          expect(described_class.new(rule, conversation, { changed_attributes: { status: [nil, 'open'] } }).perform).to be(true)
        end
      end

      context 'when conditions in rule does not match with object' do
        it 'will return false' do
          conversation.update(status: 'resolved')
          expect(described_class.new(rule, conversation, { changed_attributes: { status: %w[open resolved] } }).perform).to be(false)
        end
      end
    end

    context 'when conditions based on filter_operator start_with' do
      before do
        contact = conversation.contact
        contact.update(phone_number: '+918484848484')
        rule.conditions = [
          { 'values': ['+918484'], 'attribute_key': 'phone_number', 'query_operator': 'OR', 'filter_operator': 'starts_with' },
          { 'values': ['test'], 'attribute_key': 'email', 'query_operator': nil, 'filter_operator': 'contains' }
        ]
        rule.save
      end

      context 'when conditions in rule matches with object' do
        it 'will return true' do
          expect(described_class.new(rule, conversation, { changed_attributes: {} }).perform).to be(true)
        end
      end

      context 'when conditions in rule does not match with object' do
        it 'will return false' do
          conversation.contact.update(phone_number: '+918585858585')
          expect(described_class.new(rule, conversation, { changed_attributes: {} }).perform).to be(false)
        end
      end
    end

    context 'when conditions check assignee presence' do
      let(:agent_bot) { create(:agent_bot, account: account) }

      before do
        conversation.update!(ai_assignee: agent_bot)
      end

      it 'treats AgentBot ownership as present' do
        rule.update!(conditions: [{ 'values': [], 'attribute_key': 'assignee_id', 'query_operator': nil, 'filter_operator': 'is_present' }])

        expect(described_class.new(rule, conversation, { changed_attributes: {} }).perform).to be(true)
      end

      it 'does not treat AgentBot ownership as absent' do
        rule.update!(conditions: [{ 'values': [], 'attribute_key': 'assignee_id', 'query_operator': nil, 'filter_operator': 'is_not_present' }])

        expect(described_class.new(rule, conversation, { changed_attributes: {} }).perform).to be(false)
      end
    end

    context 'when conditions include a Cosmos condition' do
      let(:cosmos_condition) do
        { 'values': ['the customer wants a refund'], 'attribute_key': 'cosmos_condition', 'query_operator': nil, 'filter_operator': 'detects' }
      end
      let(:cosmos_answers) { { 1 => true } }

      before do
        account.enable_features!('cosmos_classifier')
        allow(Cosmos::AutomationConditionService).to receive(:new)
          .and_return(instance_double(Cosmos::AutomationConditionService, perform: cosmos_answers))
      end

      it 'passes the rule conditions and the message to Cosmos' do
        rule.update!(conditions: [cosmos_condition])

        described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform

        expect(Cosmos::AutomationConditionService).to have_received(:new)
          .with(conditions: rule.conditions, conversation: conversation, message: message)
      end

      it 'does not ask Cosmos when another condition already rules the match out' do
        rule.update!(conditions: [
                       { 'values': ['resolved'], 'attribute_key': 'status', 'query_operator': 'AND', 'filter_operator': 'equal_to' },
                       cosmos_condition
                     ])

        expect(described_class.new(rule, conversation, { changed_attributes: {} }).perform).to be(false)
        expect(Cosmos::AutomationConditionService).not_to have_received(:new)
      end

      it 'does not ask Cosmos when another condition already decides the match' do
        rule.update!(conditions: [
                       { 'values': ['open'], 'attribute_key': 'status', 'query_operator': 'OR', 'filter_operator': 'equal_to' },
                       cosmos_condition
                     ])

        expect(described_class.new(rule, conversation, { changed_attributes: {} }).perform).to be(true)
        expect(Cosmos::AutomationConditionService).not_to have_received(:new)
      end

      it 'does not ask Cosmos about an agent reply when the rule is for customer messages' do
        message.update!(message_type: :outgoing)
        rule.update!(conditions: [
                       { 'values': ['incoming'], 'attribute_key': 'message_type', 'query_operator': 'AND', 'filter_operator': 'equal_to' },
                       cosmos_condition
                     ])

        expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(false)
        expect(Cosmos::AutomationConditionService).not_to have_received(:new)
      end

      it 'combines a detected condition with the other conditions using AND' do
        rule.update!(conditions: [
                       { 'values': ['open'], 'attribute_key': 'status', 'query_operator': 'AND', 'filter_operator': 'equal_to' },
                       cosmos_condition
                     ])

        expect(described_class.new(rule, conversation, { changed_attributes: {} }).perform).to be(true)
      end

      it 'does not match when Cosmos does not detect the condition' do
        rule.update!(conditions: [
                       { 'values': ['open'], 'attribute_key': 'status', 'query_operator': 'AND', 'filter_operator': 'equal_to' },
                       cosmos_condition
                     ])
        cosmos_answers[1] = false

        expect(described_class.new(rule, conversation, { changed_attributes: {} }).perform).to be(false)
      end

      it 'lets a detected condition satisfy an OR chain on its own' do
        rule.update!(conditions: [
                       { 'values': ['resolved'], 'attribute_key': 'status', 'query_operator': 'OR', 'filter_operator': 'equal_to' },
                       cosmos_condition
                     ])

        expect(described_class.new(rule, conversation, { changed_attributes: {} }).perform).to be(true)
      end
    end

    context 'when Cosmos cannot judge a Cosmos condition' do
      let(:endpoint) { 'https://openrouter.example/v1/systemone' }
      let(:cosmos_condition) do
        { 'values': ['the customer wants a refund'], 'attribute_key': 'cosmos_condition', 'query_operator': nil, 'filter_operator': 'detects' }
      end

      before do
        account.enable_features!('cosmos_classifier')
        allow(GlobalConfigService).to receive(:load).and_call_original
        allow(GlobalConfigService).to receive(:load).with('COSMOS_OPENROUTER_DECISION_MODEL_ENDPOINT', nil).and_return('https://openrouter.example')
        allow(GlobalConfigService).to receive(:load).with('COSMOS_OPENROUTER_API_KEY', nil).and_return('secret-key')
        stub_request(:post, endpoint).to_return(status: 200, body: { answers: { '0' => { 'noul' => 0.9 }, '1' => { 'noul' => 0.9 } } }.to_json,
                                                headers: { 'Content-Type' => 'application/json' })
      end

      it 'matches through another condition without needing Cosmos, even while Cosmos is failing' do
        stub_request(:post, endpoint).to_return(status: 500, body: 'upstream error')
        rule.update!(conditions: [
                       { 'values': ['open'], 'attribute_key': 'status', 'query_operator': 'OR', 'filter_operator': 'equal_to' },
                       cosmos_condition
                     ])

        expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(true)
        expect(a_request(:post, endpoint)).not_to have_been_made
      end

      it 'does not match when the rule depends on Cosmos and the request fails' do
        stub_request(:post, endpoint).to_return(status: 500, body: 'upstream error')
        rule.update!(conditions: [cosmos_condition])

        expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(false)
        expect(a_request(:post, endpoint)).to have_been_made.once
      end

      it 'does not match a private note and never sends it to Cosmos' do
        rule.update!(conditions: [cosmos_condition])
        message.update!(private: true)

        expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(false)
        expect(a_request(:post, endpoint)).not_to have_been_made
      end

      it 'still lets the other conditions of the rule decide for a private note' do
        rule.update!(conditions: [
                       { 'values': [true], 'attribute_key': 'private_note', 'query_operator': 'OR', 'filter_operator': 'equal_to' },
                       cosmos_condition
                     ])
        message.update!(private: true)

        expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(true)
        expect(a_request(:post, endpoint)).not_to have_been_made
      end

      it 'pauses the Cosmos condition when the feature is revoked, keeping the rule active' do
        rule.update!(conditions: [cosmos_condition])
        account.disable_features!('cosmos_classifier')

        expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(false)
        expect(a_request(:post, endpoint)).not_to have_been_made
        expect(rule.reload).to be_active
        expect(rule.authorization_error_count).to eq(0)
      end
    end

    context 'when conditions based on messages attributes' do
      context 'when filter_operator is equal_to' do
        before do
          rule.conditions = [
            { 'values': ['test text'], 'attribute_key': 'content', 'query_operator': 'AND', 'filter_operator': 'equal_to' },
            { 'values': ['incoming'], 'attribute_key': 'message_type', 'query_operator': nil, 'filter_operator': 'equal_to' }
          ]
          rule.save
        end

        it 'will return true when conditions matches' do
          expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(true)
        end

        it 'will return false when conditions in rule does not match' do
          message.update!(message_type: :outgoing)
          expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(false)
        end
      end

      context 'when filtering private notes' do
        before do
          rule.conditions = [
            { 'values': [true], 'attribute_key': 'private_note', 'query_operator': nil, 'filter_operator': 'equal_to' }
          ]
          rule.save
        end

        it 'will return true when the message is a private note' do
          message.update!(private: true)

          expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(true)
        end

        it 'will return false when the message is not a private note' do
          message.update!(private: false)

          expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(false)
        end
      end

      context 'when filter_operator is on processed_message_content' do
        before do
          rule.conditions = [
            { 'values': ['help'], 'attribute_key': 'content', 'query_operator': 'AND', 'filter_operator': 'contains' },
            { 'values': ['incoming'], 'attribute_key': 'message_type', 'query_operator': nil, 'filter_operator': 'equal_to' }
          ]
          rule.save
        end

        let(:conversation) { create(:conversation, account: account, inbox: email_inbox) }
        let(:message) do
          create(:message, account: account, conversation: conversation, content: "We will help you\n\n\n test",
                           inbox: conversation.inbox, message_type: :incoming,
                           content_attributes: { email: { text_content: { quoted: 'We will help you' } } })
        end

        it 'will return true for processed_message_content matches' do
          message
          expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(true)
        end

        it 'will return false when processed_message_content does no match' do
          rule.update(conditions: [{ 'values': ['text'], 'attribute_key': 'content', 'query_operator': nil, 'filter_operator': 'contains' }])

          expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(false)
        end
      end

      context 'when filtering messages based on conversation attributes' do
        let(:conversation) { create(:conversation, account: account, status: :open, priority: :high) }
        let(:message) do
          create(:message, account: account, conversation: conversation, content: 'Test message',
                           inbox: conversation.inbox, message_type: :incoming)
        end

        it 'will return true when conversation status matches' do
          rule.update(conditions: [{ 'values': ['open'], 'attribute_key': 'status', 'query_operator': nil, 'filter_operator': 'equal_to' }])
          expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(true)
        end

        it 'will return false when conversation status does not match' do
          rule.update(conditions: [{ 'values': ['resolved'], 'attribute_key': 'status', 'query_operator': nil, 'filter_operator': 'equal_to' }])
          expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(false)
        end

        it 'will return true when conversation priority matches' do
          rule.update(conditions: [{ 'values': ['high'], 'attribute_key': 'priority', 'query_operator': nil, 'filter_operator': 'equal_to' }])
          expect(described_class.new(rule, conversation, { message: message, changed_attributes: {} }).perform).to be(true)
        end
      end
    end
  end
end
