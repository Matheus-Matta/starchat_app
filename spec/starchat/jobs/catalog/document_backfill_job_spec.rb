require 'rails_helper'

RSpec.describe 'Catalog::DocumentBackfillJob' do
  let(:account) { create(:account) }
  let(:found) { create(:contact, account: account, custom_attributes: { 'cpf' => '52998224725' }) }
  let(:typed) { create(:contact, account: account, custom_attributes: { 'cpf' => '52998224725' }) }
  let(:known) { create(:contact, account: account) }

  before do
    typed.create_catalog_customer_profile!(account: account, document: '11222333000181', document_source: 'agent')
    known.create_catalog_customer_profile!(account: account, document: '11222333000181', document_source: 'agent')
  end

  it 'fills the contacts without a document in batches, never over a typed one, and their orders' do
    old_order = Catalog::Cart.create!(account: account, conversation: create(:conversation, account: account, contact: found),
                                      contact: found, source: 'customer', status: 'closed')
    known_order = Catalog::Cart.create!(account: account, conversation: create(:conversation, account: account, contact: known),
                                        contact: known, source: 'customer', status: 'closed')

    perform_enqueued_jobs(only: [Catalog::DocumentBackfillJob, Catalog::DocumentBackfillBatchJob]) do
      Catalog::DocumentBackfillJob.perform_later(account)
    end

    expect(found.reload.catalog_customer_profile).to have_attributes(document: '52998224725', document_source: 'backfill')
    expect(typed.reload.catalog_customer_profile.document).to eq('11222333000181')
    expect([old_order.reload.customer_document, known_order.reload.customer_document]).to eq(%w[52998224725 11222333000181])
  end
end
