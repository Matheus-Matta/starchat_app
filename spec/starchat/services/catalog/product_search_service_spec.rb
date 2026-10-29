require 'rails_helper'

RSpec.describe Catalog::ProductSearchService do
  let(:account) { create(:account) }
  let(:embedding_service) { instance_double(Cosmos::Llm::EmbeddingService, get_embedding: Array.new(1536, 0.1)) }
  let!(:sofa) { account.catalog_products.create!(name: 'Fabric sofa', variants_attributes: [{ sku: 'SOFA', price: 1 }]) }
  let!(:lamp) { account.catalog_products.create!(name: 'Floor lamp', variants_attributes: [{ sku: 'LAMP', price: 1 }]) }

  before do
    allow(Cosmos::Llm::EmbeddingService).to receive(:new).and_return(embedding_service)
    lamp.update_column(:embedding, Array.new(1536, 0.1))
  end

  it 'returns exact matches first, then products close in meaning' do
    expect(described_class.new(account: account, query: 'sofa').perform).to eq([sofa, lamp])
  end

  it 'leaves out inactive products' do
    lamp.update!(active: false)

    expect(described_class.new(account: account, query: 'something to light the room').perform).to be_empty
  end

  it 'indexes name, category, brand, options and description' do
    sofa.update!(description: '<p>Soft <b>gray</b> fabric</p>', category: account.catalog_categories.create!(name: 'Living'))

    expect(described_class.search_text(sofa)).to eq('Fabric sofa. Living. Soft gray fabric')
  end
end
