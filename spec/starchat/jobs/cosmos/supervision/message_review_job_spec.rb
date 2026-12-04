require 'rails_helper'

RSpec.describe Cosmos::Supervision::MessageReviewJob, type: :job do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:agent) { create(:user, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:assistant) { create(:cosmos_assistant, account: account, supervision_rules: ['Be polite'], config: { feature_supervision: true }) }
  let(:message) { agent_message }
  let(:review_service) { instance_double(Cosmos::Supervision::MessageReviewService) }
  let(:alert_service) { instance_double(Cosmos::Supervision::AlertService, perform: nil) }
  let(:usage_key) { Starchat::Account::PlanUsageAndLimits::COSMOS_RESPONSES_USAGE }

  before do
    create(:cosmos_inbox, cosmos_assistant: assistant, inbox: inbox)
    allow(Cosmos::Supervision::MessageReviewService).to receive(:new).and_call_original
    allow(Cosmos::Supervision::MessageReviewService).to receive(:new).with(hash_including(:messages)).and_return(review_service)
    allow(Cosmos::Supervision::AlertService).to receive(:new).and_return(alert_service)
  end

  def agent_message(content = 'Hi')
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: agent, content: content)
  end

  it 'warns the admins about each message that broke a rule' do
    review = { violations: [{ rule: 'Be polite', explanation: 'Rude' }], better_reply: 'Hello!' }
    allow(review_service).to receive(:perform).and_return(message => review)

    described_class.perform_now(message)

    expect(Cosmos::Supervision::AlertService).to have_received(:new).with(message: message, assistant: assistant, review: review)
  end

  it 'stays quiet when the messages follow the rules or the review failed' do
    allow(review_service).to receive(:perform).and_return({}, nil)

    2.times { described_class.perform_now(message) }

    expect(alert_service).not_to have_received(:perform)
  end

  it 'reviews nothing once supervision was turned off' do
    allow(review_service).to receive(:perform)
    assistant.update!(config: { feature_supervision: false })

    described_class.perform_now(message)

    expect(review_service).not_to have_received(:perform)
  end

  it 'reviews the messages an agent sent in a row once, when the last one is due' do
    allow(review_service).to receive(:perform).and_return({})
    first = agent_message('Hi')
    travel 1.minute
    second = agent_message('It arrives tomorrow')
    travel 2.minutes
    third = agent_message('Anything else?')

    [first, second, third].each { |sent| described_class.perform_now(sent) }

    expect(Cosmos::Supervision::MessageReviewService).to have_received(:new).once
                                                                            .with(messages: [first, second, third], assistant: assistant)
    expect(account.reload.custom_attributes[Starchat::Account::PlanUsageAndLimits::COSMOS_RESPONSES_USAGE].to_i).to eq(1)
  end

  it 'reviews apart the messages the agent sent after a pause' do
    allow(review_service).to receive(:perform).and_return({})
    before_pause = agent_message('Hi')
    travel described_class::REVIEW_DELAY + 1.second
    after_pause = agent_message('Still there?')

    [before_pause, after_pause].each { |sent| described_class.perform_now(sent) }

    expect(Cosmos::Supervision::MessageReviewService).to have_received(:new).with(messages: [before_pause], assistant: assistant)
    expect(Cosmos::Supervision::MessageReviewService).to have_received(:new).with(messages: [after_pause], assistant: assistant)
  end

  it 'reviews a long run in parts, without leaving its oldest messages out' do
    allow(review_service).to receive(:perform).and_return({})
    sent = Array.new(35) do |index|
      travel 1.minute
      agent_message("Reply #{index}")
    end

    sent.each { |each_message| described_class.perform_now(each_message) }

    expect(Cosmos::Supervision::MessageReviewService).to have_received(:new).with(messages: sent.first(30), assistant: assistant)
    expect(Cosmos::Supervision::MessageReviewService).to have_received(:new).with(messages: sent.last(5), assistant: assistant)
    expect(account.reload.custom_attributes[Starchat::Account::PlanUsageAndLimits::COSMOS_RESPONSES_USAGE].to_i).to eq(2)
  end

  it 'keeps in the run the agent messages before a batch of catalog cards' do
    allow(review_service).to receive(:perform).and_return({})
    before_cards = agent_message('Here are some sofas')
    60.times do |index|
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: agent,
                       content: "Sofa #{index}", content_attributes: { catalog_generated: true })
    end
    travel 1.minute
    after_cards = agent_message('Which one do you like?')

    [before_cards, after_cards].each { |each_message| described_class.perform_now(each_message) }

    expect(Cosmos::Supervision::MessageReviewService).to have_received(:new).once.with(messages: [before_cards, after_cards], assistant: assistant)
  end

  it 'still reviews the run when its last message was deleted, and leaves the deleted one out' do
    allow(review_service).to receive(:perform).and_return({})
    kept = agent_message('You are slow')
    travel 2.minutes
    deleted = agent_message('Whatever')
    described_class.perform_now(kept)
    deleted.update!(content: 'This message was deleted', content_attributes: { deleted: true })

    described_class.perform_now(deleted)

    expect(Cosmos::Supervision::MessageReviewService).to have_received(:new).once.with(messages: [kept], assistant: assistant)
  end

  it 'keeps a meeting message, deleted before the review, from leaving the message before it unreviewed' do
    allow(review_service).to receive(:perform).and_return({})
    written = agent_message('You are slow')
    meeting = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: agent,
                               content: 'Bruno has started a meeting', content_type: :integrations, content_attributes: { type: 'dyte' })
    # The listener decides on each message as it is created.
    enqueued = [written, meeting].select { |sent| described_class.run_member?(sent) }
    meeting.update!(content: 'This message was deleted', content_type: :text, content_attributes: { deleted: true })

    enqueued.each { |sent| described_class.perform_now(sent) }

    expect(Cosmos::Supervision::MessageReviewService).to have_received(:new).once.with(messages: [written], assistant: assistant)
  end

  it 'stops reviewing a long run where the credits end' do
    allow(review_service).to receive(:perform).and_return({})
    account.update!(limits: { 'cosmos_responses' => 10 })
    account.update_columns(custom_attributes: { usage_key => 9 })
    sent = Array.new(61) do |index|
      travel 1.minute
      agent_message("Reply #{index}")
    end

    described_class.perform_now(Message.find(sent.last.id))

    expect(Cosmos::Supervision::MessageReviewService).to have_received(:new).once
    expect(account.reload.custom_attributes[usage_key].to_i).to eq(10)
  end
end
