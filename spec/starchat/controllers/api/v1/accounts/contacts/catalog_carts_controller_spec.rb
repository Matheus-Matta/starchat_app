require 'rails_helper'

RSpec.describe 'Contact catalog carts API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:contact) { create(:contact, account: account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:other_inbox) { create(:inbox, account: account) }
  let(:carts_url) { "/api/v1/accounts/#{account.id}/contacts/#{contact.id}/catalog_carts" }
  let(:sofa) { account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA', price: 2000 }]) }

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    account.enable_features!('catalog')
  end

  it 'lists the carts of the contact from the conversations the agent can see' do
    visible = create(:conversation, account: account, inbox: inbox, contact: contact)
    hidden = create(:conversation, account: account, inbox: other_inbox, contact: contact)
    [visible, hidden].each do |conversation|
      Catalog::CartService.new(conversation: conversation, added_by: 'agent').add_item(variant: sofa.default_variant, quantity: 2)
    end

    get carts_url, headers: agent.create_new_auth_token, as: :json

    cart = response.parsed_body['payload'].sole
    expect([cart['conversation_id'], cart['status'], cart['total']]).to eq([visible.display_id, 'open', '4000.0'])
    expect(cart['items'].map { |item| [item['name'], item['quantity']] }).to eq([%w[Sofa 2.0]])
  end

  it 'is not available when the catalog feature is disabled' do
    account.disable_features!('catalog')

    get carts_url, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:forbidden)
  end
end
