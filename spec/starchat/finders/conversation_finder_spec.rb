require 'rails_helper'

RSpec.describe ConversationFinder do
  describe 'cosmos conversations' do
    let(:account) { create(:account) }
    let(:admin) { create(:user, account: account, role: :administrator) }
    let(:inbox) { create(:inbox, account: account) }

    before { Current.account = account }

    it 'lists the pending conversations Cosmos is attending, whatever status the list filters by' do
      pending_conversation = create(:conversation, account: account, inbox: inbox, status: :pending)
      create(:conversation, account: account, inbox: inbox, status: :open)

      result = described_class.new(admin, { status: 'open', assignee_type: 'all', conversation_type: 'cosmos' }).perform

      expect(result[:conversations].map(&:id)).to eq([pending_conversation.id])
      expect(result[:count][:all_count]).to eq(1)
    end
  end

  describe '#perform_meta_only' do
    let(:account) { create(:account) }
    let(:agent) { create(:user, account: account, role: :agent) }
    let(:other_agent) { create(:user, account: account, role: :agent) }
    let(:inbox) { create(:inbox, account: account) }

    before do
      Current.account = account
      create(:inbox_member, user: agent, inbox: inbox)
      account.account_users.find_by(user: agent).update!(
        role: :agent,
        custom_role: create(:custom_role, account: account, permissions: %w[conversation_participating_manage])
      )
    end

    it 'counts participant-filtered conversations once when assigned conversations have multiple participants' do
      assigned_conversation = create(:conversation, account: account, inbox: inbox, assignee: agent)
      participating_conversation = create(:conversation, account: account, inbox: inbox, assignee: other_agent)
      create(:conversation, account: account, inbox: inbox, assignee: other_agent)

      2.times do
        participant = create(:user, account: account, role: :agent)
        create(:inbox_member, user: participant, inbox: inbox)
        create(:conversation_participant, account: account, conversation: assigned_conversation, user: participant)
      end
      create(:conversation_participant, account: account, conversation: participating_conversation, user: agent)

      result = described_class.new(agent, { status: 'open' }).perform_meta_only

      expect(result[:count]).to eq({
                                     mine_count: 1,
                                     assigned_count: 2,
                                     unassigned_count: 0,
                                     all_count: 2
                                   })
    end
  end
end
