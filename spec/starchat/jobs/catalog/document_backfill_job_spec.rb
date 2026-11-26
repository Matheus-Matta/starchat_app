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

    # Rails can reload the batch job class after the filter is built.
    batch_job = ->(job) { job.class.name == 'Catalog::DocumentBackfillBatchJob' } # rubocop:disable Style/ClassEqualityComparison
    perform_enqueued_jobs(only: batch_job) do
      Catalog::DocumentBackfillJob.perform_now(account)
    end

    expect(found.reload.catalog_customer_profile).to have_attributes(document: '52998224725', document_source: 'backfill')
    expect(typed.reload.catalog_customer_profile.document).to eq('11222333000181')
    expect([old_order.reload.customer_document, known_order.reload.customer_document]).to eq(%w[52998224725 11222333000181])
  end

  [true, false].each do |profile_exists|
    it "preserves a correction saved during the scan (existing profile: #{profile_exists})" do
      profile = found.create_catalog_customer_profile!(account: account) if profile_exists
      finder = instance_double(Catalog::DocumentFinderService)
      allow(Catalog::DocumentFinderService).to receive(:new).and_return(finder)
      allow(finder).to receive(:perform) do
        profile ||= found.build_catalog_customer_profile(account: account)
        profile.update!(document: '11222333000181', document_source: 'agent')
        '52998224725'
      end

      Catalog::DocumentBackfillBatchJob.perform_now(account, [found.id])

      expect(found.reload.catalog_customer_profile).to have_attributes(document: '11222333000181', document_source: 'agent')
    end
  end

  it 'does not replace a document already recorded on an open cart' do
    found.create_catalog_customer_profile!(account: account)
    cart = Catalog::Cart.create!(account: account, conversation: create(:conversation, account: account, contact: found),
                                 contact: found, source: 'agent', customer_document: '11222333000181')

    Catalog::DocumentBackfillBatchJob.perform_now(account, [found.id])

    expect(found.reload.catalog_customer_profile.document).to eq('52998224725')
    expect(cart.reload.customer_document).to eq('11222333000181')
  end
end
