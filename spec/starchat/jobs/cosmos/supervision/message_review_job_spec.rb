require 'rails_helper'

RSpec.describe Cosmos::Supervision::MessageReviewJob, type: :job do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:assistant) { create(:cosmos_assistant, account: account, supervision_rules: ['Be polite'], config: { feature_supervision: true }) }
  let(:message) { create(:message, account: account, inbox: inbox, message_type: :outgoing, sender: create(:user, account: account)) }
  let(:review_service) { instance_double(Cosmos::Supervision::MessageReviewService) }
  let(:alert_service) { instance_double(Cosmos::Supervision::AlertService, perform: nil) }

  before do
    create(:cosmos_inbox, cosmos_assistant: assistant, inbox: inbox)
    allow(Cosmos::Supervision::MessageReviewService).to receive(:new).and_return(review_service)
    allow(Cosmos::Supervision::AlertService).to receive(:new).and_return(alert_service)
  end

  it 'warns the admins when the message breaks a rule' do
    review = { violations: [{ rule: 'Be polite', explanation: 'Rude' }], better_reply: 'Hello!' }
    allow(review_service).to receive(:perform).and_return(review)

    described_class.perform_now(message)

    expect(Cosmos::Supervision::AlertService).to have_received(:new).with(message: message, assistant: assistant, review: review)
  end

  it 'stays quiet when the message follows the rules or the review failed' do
    allow(review_service).to receive(:perform).and_return({ violations: [], better_reply: nil }, nil)

    2.times { described_class.perform_now(message) }

    expect(alert_service).not_to have_received(:perform)
  end

  it 'reviews nothing once supervision was turned off' do
    allow(review_service).to receive(:perform)
    assistant.update!(config: { feature_supervision: false })

    described_class.perform_now(message)

    expect(review_service).not_to have_received(:perform)
  end
end
