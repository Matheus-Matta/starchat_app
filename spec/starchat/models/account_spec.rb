# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Account, type: :model do
  include ActiveJob::TestHelper

  describe 'associations' do
    it { is_expected.to have_many(:sla_policies).dependent(:destroy_async) }
    it { is_expected.to have_many(:applied_slas).dependent(:destroy_async) }
    it { is_expected.to have_many(:custom_roles).dependent(:destroy_async) }
  end

  describe '#selected_feature_flags=' do
    it 'keeps advanced assignment enabled when assignment v2 is selected for a business account' do
      account = build(:account, custom_attributes: { 'plan_name' => 'Business' })

      account.selected_feature_flags = [:feature_assignment_v2]

      expect(account).to be_feature_assignment_v2
      expect(account).to be_feature_advanced_assignment
    end

    it 'disables advanced assignment when assignment v2 is not selected' do
      account = build(:account, custom_attributes: { 'plan_name' => 'Business' })
      account.enable_features(:assignment_v2, :advanced_assignment)

      account.selected_feature_flags = []

      expect(account).not_to be_feature_assignment_v2
      expect(account).not_to be_feature_advanced_assignment
    end
  end

  describe '#auto_translate_enabled?' do
    it 'needs both the auto translate flag and Cosmos tasks' do
      account = create(:account, settings: { auto_translate: true })
      account.enable_features('auto_translate')
      account.disable_features('cosmos_tasks')

      expect(account).not_to be_auto_translate_enabled
      account.enable_features('cosmos_tasks')
      expect(account).to be_auto_translate_enabled
    end

    it 'stays off until the account switches it on' do
      account = create(:account)
      account.enable_features('auto_translate', 'cosmos_tasks')

      expect(account).not_to be_auto_translate_enabled
    end
  end

  describe '#api_and_webhooks_enabled?' do
    let(:account) { create(:account) }

    # Every account in this fork is enterprise, so there is no cloud plan gate left to
    # honour here: the API and webhooks are on regardless of the stored flag.
    it 'is always enabled, on cloud or self-hosted' do
      [true, false].each do |on_cloud|
        allow(StarchatsApp).to receive(:starchats_cloud?).and_return(on_cloud)
        account.disable_features!('api_and_webhooks')

        expect(account.api_and_webhooks_enabled?).to be true
      end
    end
  end

  describe 'sla_policies' do
    let!(:account) { create(:account) }
    let!(:sla_policy) { create(:sla_policy, account: account) }

    it 'returns associated sla policies' do
      expect(account.sla_policies).to eq([sla_policy])
    end

    it 'deletes associated sla policies' do
      perform_enqueued_jobs do
        account.destroy!
      end
      expect { sla_policy.reload }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  context 'with usage_limits' do
    let(:cosmos_limits) { { documents: StarchatsApp.max_limit, responses: StarchatsApp.max_limit }.with_indifferent_access }
    let(:account) { create(:account) }
    let(:assistant) { create(:cosmos_assistant, account: account) }

    before do
      allow(StarchatsApp).to receive(:starchats_cloud?).and_return(true)
      create(:installation_config, name: 'ACCOUNT_AGENTS_LIMIT', value: 20)
    end

    describe 'when cosmos limits are calculated' do
      before do
        create_list(:cosmos_document, 3, account: account, assistant: assistant, status: :available)
      end

      ## Document
      it 'updates document count accurately' do
        account.update_document_usage
        expect(account.custom_attributes['cosmos_documents_usage']).to eq(3)
      end

      it 'handles zero documents' do
        account.cosmos_documents.destroy_all
        account.update_document_usage
        expect(account.custom_attributes['cosmos_documents_usage']).to eq(0)
      end

      it 'reflects document limits' do
        document_limits = account.usage_limits[:cosmos][:documents]

        expect(document_limits[:consumed]).to eq 3
        expect(document_limits[:current_available]).to eq cosmos_limits[:documents] - 3
      end

      ## Responses
      it 'incrementing responses updates usage_limits' do
        account.increment_response_usage

        responses_limits = account.usage_limits[:cosmos][:responses]

        expect(account.custom_attributes['cosmos_responses_usage']).to eq 1
        expect(responses_limits[:consumed]).to eq 1
        expect(responses_limits[:current_available]).to eq cosmos_limits[:responses] - 1
      end

      it 'reseting responses limits updates usage_limits' do
        account.custom_attributes['cosmos_responses_usage'] = 30
        account.save!

        responses_limits = account.usage_limits[:cosmos][:responses]

        expect(responses_limits[:consumed]).to eq 30
        expect(responses_limits[:current_available]).to eq cosmos_limits[:responses] - 30

        account.reset_response_usage
        responses_limits = account.usage_limits[:cosmos][:responses]

        expect(account.custom_attributes['cosmos_responses_usage']).to eq 0
        expect(responses_limits[:consumed]).to eq 0
        expect(responses_limits[:current_available]).to eq cosmos_limits[:responses]
      end

      it 'returns monthly limit accurately' do
        expect(account.cosmos_monthly_limit).to eq cosmos_limits
      end

      it 'current_available is never out of bounds' do
        account.custom_attributes['cosmos_responses_usage'] = 3000
        account.save!

        responses_limits = account.usage_limits[:cosmos][:responses]
        expect(responses_limits[:consumed]).to eq 3000
        expect(responses_limits[:current_available]).to eq cosmos_limits[:responses] - 3000

        account.custom_attributes['cosmos_responses_usage'] = -100
        account.save!

        responses_limits = account.usage_limits[:cosmos][:responses]
        expect(responses_limits[:consumed]).to eq 0
        expect(responses_limits[:current_available]).to eq cosmos_limits[:responses]
      end
    end

    describe 'when cosmos limits are not configured' do
      it 'returns default values' do
        expect(account.cosmos_monthly_limit).to eq(
          { documents: StarchatsApp.max_limit, responses: StarchatsApp.max_limit }.with_indifferent_access
        )
      end
    end

    describe 'when limits are configured for an account' do
      before do
        account.update(limits: { cosmos_documents: 5555, cosmos_responses: 9999 })
      end

      it 'returns limits based on custom attributes' do
        usage_limits = account.usage_limits
        expect(usage_limits[:cosmos][:documents][:total_count]).to eq(5555)
        expect(usage_limits[:cosmos][:responses][:total_count]).to eq(9999)
      end
    end

    describe 'audit logs' do
      it 'returns audit logs' do
        # checking whether associated_audits method is present
        expect(account.associated_audits.present?).to be false
      end

      it 'creates audit logs when account is updated' do
        account.update(name: 'New Name')
        expect(Audited::Audit.where(auditable_type: 'Account', action: 'update', auditable_id: account.id).count).to eq 1
      end
    end

    it 'returns max limits from global config when enterprise version' do
      expect(account.usage_limits[:agents]).to eq(20)
    end

    it 'returns max limits from account when enterprise version' do
      account.update(limits: { agents: 10 })
      expect(account.usage_limits[:agents]).to eq(10)
    end

    it 'returns limits based on subscription' do
      account.update(limits: { agents: 10 }, custom_attributes: { subscribed_quantity: 5 })
      expect(account.usage_limits[:agents]).to eq(5)
    end

    it 'returns max limits from global config if account limit is absent' do
      account.update(limits: { agents: '' })
      expect(account.usage_limits[:agents]).to eq(20)
    end

    it 'returns max limits from app limit if account limit and installation config is absent' do
      account.update(limits: { agents: '' })
      InstallationConfig.where(name: 'ACCOUNT_AGENTS_LIMIT').update(value: '')

      expect(account.usage_limits[:agents]).to eq(StarchatsApp.max_limit)
    end
  end

  describe 'subscribed_features' do
    let(:account) { create(:account) }

    it 'returns the enabled account features' do
      account.enable_features!(:sla, :custom_roles)

      expect(account.subscribed_features).to include('sla', 'custom_roles')
    end

    it 'returns the default enabled features for new accounts' do
      expect(account.subscribed_features).to be_present
    end
  end

  describe 'default features' do
    before do
      InstallationConfig.find_or_initialize_by(name: 'ACCOUNT_LEVEL_FEATURE_DEFAULTS').update!(
        value: Featurable::FEATURE_LIST,
        locked: true
      )
    end

    it 'enables Cosmos V2 for new self-hosted enterprise accounts' do
      allow(StarchatsApp).to receive(:self_hosted_enterprise?).and_return(true)

      account = create(:account)

      expect(account).to be_feature_enabled('cosmos_integration')
      expect(account).to be_feature_enabled('cosmos_integration_v2')
      expect(account.cosmos_preferences[:models]['assistant']).to eq('gpt-5.2')
      expect(account.cosmos_models).to be_nil
    end

    it 'marks new cloud accounts as eligible for the Cosmos V2 paid-plan default' do
      allow(StarchatsApp).to receive(:self_hosted_enterprise?).and_return(false)
      allow(StarchatsApp).to receive(:starchats_cloud?).and_return(true)

      account = create(:account)

      expect(account.internal_attributes[Starchat::Account::COSMOS_V2_DEFAULT_ELIGIBLE]).to be true
      expect(account).not_to be_feature_enabled('cosmos_integration')
      expect(account).not_to be_feature_enabled('cosmos_integration_v2')
    end
  end

  describe 'cosmos document sync cadence' do
    let(:account) { create(:account) }

    it 'has no cadence when installation config is missing' do
      account.update!(custom_attributes: { plan_name: 'business' })
      expect(account.cosmos_document_sync_interval).to be_nil
    end

    it 'uses configured plan intervals from installation config' do
      intervals = {
        business: 48,
        enterprise: 24
      }
      create(:installation_config, name: 'COSMOS_DOCUMENT_AUTO_SYNC_INTERVALS', value: intervals.to_json)
      account.update!(custom_attributes: { plan_name: 'business' })

      expect(account.cosmos_document_sync_interval).to eq(2.days)
    end

    it 'normalizes configured plan name casing' do
      create(:installation_config, name: 'COSMOS_DOCUMENT_AUTO_SYNC_INTERVALS', value: { business: 24 }.to_json)
      account.update!(custom_attributes: { plan_name: 'Business' })

      expect(account.cosmos_document_sync_interval).to eq(1.day)
    end

    it 'uses the enterprise cadence for self-hosted enterprise installs without a plan_name' do
      allow(StarchatsApp).to receive(:self_hosted_enterprise?).and_return(true)
      create(:installation_config, name: 'COSMOS_DOCUMENT_AUTO_SYNC_INTERVALS', value: { enterprise: 6 }.to_json)
      account.update!(custom_attributes: {})

      expect(account.cosmos_document_sync_interval).to eq(6.hours)
    end

    it 'allows installation config to disable a plan cadence' do
      create(:installation_config, name: 'COSMOS_DOCUMENT_AUTO_SYNC_INTERVALS', value: { business: nil }.to_json)
      account.update!(custom_attributes: { plan_name: 'business' })

      expect(account.cosmos_document_sync_interval).to be_nil
    end

    it 'has no cadence when installation config is invalid' do
      create(:installation_config, name: 'COSMOS_DOCUMENT_AUTO_SYNC_INTERVALS', value: 'invalid-json')
      account.update!(custom_attributes: { plan_name: 'business' })

      expect(account.cosmos_document_sync_interval).to be_nil
    end

    it 'treats invalid plan interval values as disabled' do
      intervals = {
        business: false,
        enterprise: { hours: 6 },
        startups: '168'
      }
      create(:installation_config, name: 'COSMOS_DOCUMENT_AUTO_SYNC_INTERVALS', value: intervals.to_json)

      account.update!(custom_attributes: { plan_name: 'business' })
      expect(account.cosmos_document_sync_interval).to be_nil

      account.update!(custom_attributes: { plan_name: 'enterprise' })
      expect(account.cosmos_document_sync_interval).to be_nil

      account.update!(custom_attributes: { plan_name: 'startups' })
      expect(account.cosmos_document_sync_interval).to be_nil
    end
  end

  describe 'account deletion' do
    let(:account) { create(:account) }
    let(:admin) { create(:user, account: account, role: :administrator) }

    describe '#mark_for_deletion' do
      it 'sets the marked_for_deletion_at and marked_for_deletion_reason attributes' do
        expect do
          account.mark_for_deletion('test_reason')
        end.to change { account.reload.custom_attributes['marked_for_deletion_at'] }.from(nil).to(be_present)
           .and change { account.reload.custom_attributes['marked_for_deletion_reason'] }.from(nil).to('test_reason')
      end

      it 'sends a notification email to admin users' do
        mailer = double
        expect(AdministratorNotifications::AccountNotificationMailer).to receive(:with).with(account: account).and_return(mailer)
        expect(mailer).to receive(:account_deletion).with(account, 'test_reason').and_return(mailer)
        expect(mailer).to receive(:deliver_later)

        account.mark_for_deletion('test_reason')
      end

      it 'returns true when successful' do
        expect(account.mark_for_deletion).to be_truthy
      end
    end

    describe '#unmark_for_deletion' do
      before do
        account.update!(
          custom_attributes: {
            'marked_for_deletion_at' => 7.days.from_now.iso8601,
            'marked_for_deletion_reason' => 'test_reason'
          }
        )
      end

      it 'removes the marked_for_deletion_at and marked_for_deletion_reason attributes' do
        expect do
          account.unmark_for_deletion
        end.to change { account.reload.custom_attributes['marked_for_deletion_at'] }.from(be_present).to(nil)
           .and change { account.reload.custom_attributes['marked_for_deletion_reason'] }.from('test_reason').to(nil)
      end

      it 'returns true when successful' do
        expect(account.unmark_for_deletion).to be_truthy
      end
    end
  end
end
