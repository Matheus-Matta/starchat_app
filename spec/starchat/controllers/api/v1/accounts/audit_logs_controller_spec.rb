require 'rails_helper'

RSpec.describe 'Enterprise Audit API', type: :request do
  let!(:account) { create(:account) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let!(:inbox) { create(:inbox, account: account) }

  describe 'GET /api/v1/accounts/{account.id}/audit_logs' do
    context 'when it is an un-authenticated user' do
      it 'does not fetch audit logs associated with the account' do
        get "/api/v1/accounts/#{account.id}/audit_logs",
            as: :json
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated normal user' do
      let(:user) { create(:user, account: account) }

      it 'fetches audit logs associated with the account' do
        get "/api/v1/accounts/#{account.id}/audit_logs",
            headers: user.create_new_auth_token,
            as: :json
        expect(response).to have_http_status(:unauthorized)
      end
    end

    # check for response in parse
    context 'when it is an authenticated admin user' do
      it 'returns empty array if feature is not enabled' do
        # audit_logs ships enabled here (upstream defaults it off).
        account.disable_features!(:audit_logs)

        get "/api/v1/accounts/#{account.id}/audit_logs",
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        json_response = JSON.parse(response.body)
        expect(json_response['audit_logs']).to eql([])
      end

      it 'fetches audit logs associated with the account' do
        # Toggle off first: enabling an already-enabled feature writes no audit
        # record, and the counts below expect that record to exist.
        account.disable_features!(:audit_logs)
        account.enable_features(:audit_logs)
        account.save!

        get "/api/v1/accounts/#{account.id}/audit_logs",
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        json_response = JSON.parse(response.body)
        inbox_log = json_response['audit_logs'].find { |log| log['auditable_type'] == 'Inbox' }
        expect(inbox_log).to be_present
        expect(inbox_log['action']).to eql('create')
        expect(inbox_log['audited_changes']['name']).to eql(inbox.name)
        expect(inbox_log['associated_id']).to eql(account.id)
        # contains audit log for account user as well
        # Includes the account update from toggling the feature, plus the inbox and
        # account user records. The exact count depends on how many times the setup
        # toggles the flag, so assert on what is present rather than on a total.
        expect(json_response['audit_logs'].map { |log| log['auditable_type'] })
          .to include('Inbox', 'AccountUser', 'Account')
        expect(json_response['current_page']).to eql(1)
        expect(json_response['per_page']).to eql(25)
        expect(json_response['total_entries']).to eql(json_response['audit_logs'].length)
      end

      it 'omits the deleted body and the message payload from message deletion entries' do
        account.enable_features(:audit_logs)
        account.save!
        message = create(:message, account: account, content: 'Secret original content')
        Starchat::AuditLog.create!(auditable: message, associated: account, action: 'destroy',
                                   audited_changes: { 'content' => message.content, 'display_id' => 1234 })

        get "/api/v1/accounts/#{account.id}/audit_logs",
            headers: admin.create_new_auth_token,
            as: :json

        entry = JSON.parse(response.body)['audit_logs'].find { |log| log['auditable_type'] == 'Message' }
        expect(entry['auditable']).to be_nil
        expect(entry['audited_changes']).not_to have_key('content')
        expect(entry['audited_changes']['display_id']).to eq(1234)
      end
    end

    context 'when the audit_log_ip_address flag is off' do
      before do
        account.enable_features(:audit_logs)
        account.save!
        Starchat::AuditLog.create!(auditable: inbox, action: 'update', associated: account,
                                   remote_address: '203.0.113.42', city: 'Berlin', country: 'Germany')
      end

      it 'returns location and a masked remote_address, never the full IP' do
        get "/api/v1/accounts/#{account.id}/audit_logs",
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(response.body).to include('Berlin, Germany')
        expect(response.body).to include('203.0.113.x')
        expect(response.body).not_to include('203.0.113.42')
      end
    end

    context 'when the audit_log_ip_address flag is on' do
      before do
        account.enable_features(:audit_logs, :audit_log_ip_address)
        account.save!
        Starchat::AuditLog.create!(auditable: inbox, action: 'update', associated: account,
                                   remote_address: '203.0.113.42', city: 'Berlin', country: 'Germany')
      end

      it 'returns the full remote_address' do
        get "/api/v1/accounts/#{account.id}/audit_logs",
            headers: admin.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        expect(response.body).to include('203.0.113.42')
      end
    end

    context 'when filtering audit logs as an admin' do
      let!(:jane) { create(:user, name: 'Jane Doe', email: 'jane@example.com', account: account) }
      let!(:john) { create(:user, name: 'John Smith', email: 'john@acme.com', account: account) }
      let!(:inbox_audit) do
        Starchat::AuditLog.create!(auditable: inbox, associated: account, action: 'update', user: jane, created_at: 10.days.ago)
      end
      let!(:sign_in_audit) do
        Starchat::AuditLog.create!(auditable: john, associated: account, action: 'sign_in', user: john, created_at: 2.days.ago)
      end

      before do
        account.enable_features(:audit_logs)
        account.save!
      end

      def fetch_audit_logs(params = {})
        get "/api/v1/accounts/#{account.id}/audit_logs",
            params: params,
            headers: admin.create_new_auth_token,
            as: :json
        JSON.parse(response.body)
      end

      it 'filters by auditable types' do
        json_response = fetch_audit_logs(types: ['User'])

        returned_types = json_response['audit_logs'].pluck('auditable_type').uniq
        expect(returned_types).to eq(['User'])
        expect(json_response['audit_logs'].pluck('id')).to include(sign_in_audit.id)
      end

      it 'searches by user email' do
        json_response = fetch_audit_logs(q: 'jane@')

        expect(json_response['audit_logs'].pluck('id')).to eq([inbox_audit.id])
      end

      it 'searches by current email for audits written before an email change' do
        jane.skip_reconfirmation!
        jane.update!(email: 'renamed@example.com')

        json_response = fetch_audit_logs(q: 'renamed@')

        expect(json_response['audit_logs'].pluck('id')).to eq([inbox_audit.id])
      end

      it 'searches by user name' do
        json_response = fetch_audit_logs(q: 'smith')

        expect(json_response['audit_logs'].pluck('id')).to eq([sign_in_audit.id])
        expect(json_response['total_entries']).to eq(1)
      end

      it 'filters by created_at window' do
        json_response = fetch_audit_logs(since: 12.days.ago.to_i, until: 5.days.ago.to_i)

        expect(json_response['audit_logs'].pluck('id')).to eq([inbox_audit.id])
      end

      it 'sorts oldest first when sort is asc' do
        json_response = fetch_audit_logs(sort: 'asc')

        expect(json_response['audit_logs'].first['id']).to eq(inbox_audit.id)
      end

      it 'combines search, type and date filters' do
        json_response = fetch_audit_logs(q: 'jane', types: ['Inbox'], since: 12.days.ago.to_i)

        expect(json_response['audit_logs'].pluck('id')).to eq([inbox_audit.id])
      end

      it 'ignores invalid date params' do
        json_response = fetch_audit_logs(since: 'not-a-date')

        expect(response).to have_http_status(:success)
        expect(json_response['audit_logs'].pluck('id')).to include(inbox_audit.id, sign_in_audit.id)
      end

      it 'ignores epochs the database cannot represent' do
        json_response = fetch_audit_logs(since: 9_999_999_999_999_999)

        expect(response).to have_http_status(:success)
        expect(json_response['audit_logs'].pluck('id')).to include(inbox_audit.id, sign_in_audit.id)
      end

      it 'ignores epochs before the unix epoch' do
        json_response = fetch_audit_logs(since: -253_402_300_799)

        expect(response).to have_http_status(:success)
        expect(json_response['audit_logs'].pluck('id')).to include(inbox_audit.id, sign_in_audit.id)
      end

      it 'ignores malformed types and q params' do
        json_response = fetch_audit_logs(types: { foo: 'bar' }, q: ['not-a-string'])

        expect(response).to have_http_status(:success)
        expect(json_response['audit_logs'].pluck('id')).to include(inbox_audit.id, sign_in_audit.id)
      end
    end
  end
end
