require 'rails_helper'

RSpec.describe RoomChannel do
  let!(:contact_inbox) { create(:contact_inbox) }
  let!(:account) { create(:account) }
  let!(:user) { create(:user, account: account) }

  before do
    stub_connection
  end

  it 'subscribes to a stream when pubsub_token is provided' do
    subscribe(pubsub_token: contact_inbox.pubsub_token)
    expect(subscription).to be_confirmed
    expect(subscription).to have_stream_for(contact_inbox.pubsub_token)
  end

  it 'subscribes to a stream when pubsub_token is provided for user' do
    subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id)
    expect(subscription).to be_confirmed
    expect(subscription).to have_stream_for(user.pubsub_token)
    expect(subscription).to have_stream_for("account_#{account.id}")
    expect(subscription).to have_stream_for(described_class.account_user_stream(account.id, user.id))
  end

  it 'closes the connection once the user is removed from the account' do
    handlers = {}
    allow(described_class).to receive(:new).and_wrap_original do |original, *args|
      original.call(*args).tap do |channel|
        allow(channel).to receive(:stream_from) { |broadcasting, &handler| handlers[broadcasting] = handler }
      end
    end
    closed_with = nil
    connection.define_singleton_method(:close) { |**options| closed_with = options }

    subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id)
    handlers.fetch(described_class.account_user_stream(account.id, user.id)).call({ event: 'account_user.removed' }.to_json)

    expect(closed_with).to eq(reason: 'unauthorized')
  end

  it 'does not subscribe a user to an account they no longer belong to' do
    user.account_users.find_by(account: account).destroy!

    expect { subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id) }
      .to raise_error(ActiveRecord::RecordNotFound)
  end

  it 'sends the agent their work preferences with presence' do
    user.account_users.find_by(account: account).update!(accepts_calls: false)

    expect { subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id) }
      .to have_broadcasted_to(user.pubsub_token).with(
        hash_including(data: hash_including(work_preferences: { 'accepts_conversations' => true, 'accepts_calls' => false }))
      )
  end

  it 'does not send work preferences to a contact' do
    expect { subscribe(pubsub_token: contact_inbox.pubsub_token) }
      .to have_broadcasted_to(contact_inbox.pubsub_token).with(hash_including(data: hash_excluding(:work_preferences)))
  end

  describe 'presence synchronization' do
    let(:account) { create(:account) }
    let(:user) { create(:user) }
    let!(:account_user) { create(:account_user, account: account, user: user) }

    before do
      allow(OnlineStatusTracker).to receive(:set_status)
      allow(OnlineStatusTracker).to receive(:update_presence)
      stub_connection
    end

    context 'when user is offline in DB' do
      before do
        account_user.update!(availability: 'offline')
      end

      it 'syncs offline status to Redis' do
        subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id)
        expect(OnlineStatusTracker).to have_received(:set_status).with(account.id, user.id, 'offline').at_least(:once)
      end
    end

    context 'when user is online in DB' do
      before do
        account_user.update!(availability: 'online')
      end

      it 'syncs online status to Redis' do
        subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id)
        expect(OnlineStatusTracker).to have_received(:set_status).with(account.id, user.id, 'online').at_least(:once)
      end
    end

    context 'when user is busy in DB' do
      before do
        account_user.update!(availability: 'busy')
      end

      it 'syncs busy status to Redis' do
        subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id)
        expect(OnlineStatusTracker).to have_received(:set_status).with(account.id, user.id, 'busy').at_least(:once)
      end
    end
  end

  describe '#unsubscribed' do
    let(:account) { create(:account) }
    let(:user) { create(:user) }
    let!(:account_user) { create(:account_user, account: account, user: user) }

    before do
      allow(OnlineStatusTracker).to receive(:set_status)
      allow(OnlineStatusTracker).to receive(:update_presence)
      stub_connection
    end

    context 'when a User disconnects' do
      before { subscribe(user_id: user.id, pubsub_token: user.pubsub_token, account_id: account.id) }

      it 'enqueues Starchat::LogUserOfflineJob with correct arguments after unsubscription' do
        expect do
          unsubscribe
        end.to have_enqueued_job(Starchat::LogUserOfflineJob)
          .with(user.id, account.id, 'connection_lost')
      end

      it 'enqueues Starchat::LogUserOfflineJob with a delay of PRESENCE_DURATION + 5 seconds' do
        freeze_time do
          expected_wait = OnlineStatusTracker::PRESENCE_DURATION + 5.seconds
          unsubscribe
          expect(Starchat::LogUserOfflineJob).to have_been_enqueued
            .at(Time.current + expected_wait)
        end
      end

      it 'enqueues PresenceBroadcastJob after unsubscription' do
        expect do
          unsubscribe
        end.to have_enqueued_job(PresenceBroadcastJob).with(account.id)
      end
    end

    context 'when a Contact disconnects (not a User)' do
      let(:contact_inbox) { create(:contact_inbox) }

      before { subscribe(pubsub_token: contact_inbox.pubsub_token) }

      it 'does NOT enqueue Starchat::LogUserOfflineJob' do
        expect do
          unsubscribe
        end.not_to have_enqueued_job(Starchat::LogUserOfflineJob)
      end
    end
  end
end
