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

  it 'matches every word anywhere in the product data, ignoring case and accents' do
    living = account.catalog_categories.create!(name: 'Sala', parent: account.catalog_categories.create!(name: 'Móveis'))
    sofa.update!(name: 'Sofá retrátil', category: living, brand: account.catalog_brands.create!(name: 'Casa Viva'),
                 product_type: 'variable', variants_attributes: [{ id: sofa.default_variant.id, name: 'Cinza', options: { 'Cor' => 'Cinza' } }])
    search = ->(query) { described_class.new(account: account, query: query).perform.to_a }
    allow(embedding_service).to receive(:get_embedding).and_raise(Cosmos::Llm::EmbeddingService::EmbeddingsError)

    expect([search.call('SOFA cinza'), search.call('moveis casa viva'), search.call('sofa azul')]).to eq([[sofa], [sofa], []])
  end

  describe 'codes the customer sends' do
    let!(:rug) { account.catalog_products.create!(name: 'Rug', reference: 'TP-200', variants_attributes: [{ sku: 'PROD-4512-AZ', price: 1 }]) }

    before { allow(embedding_service).to receive(:get_embedding).and_raise(Cosmos::Llm::EmbeddingService::EmbeddingsError) }

    it 'finds a SKU or reference typed any way, first, and flags it' do
      search = described_class.new(account: account, query: 'cód: prod 4512 az')

      expect(search.perform.to_a).to eq([rug])
      expect(search.exact_code_variants).to eq([rug.default_variant])
      expect(described_class.new(account: account, query: 'ref tp200').exact_code_product_ids.pluck(:id)).to eq([rug.id])
    end

    it 'finds a numeric code inside a longer SKU without flagging it' do
      search = described_class.new(account: account, query: '4512')

      expect(search.perform.to_a).to eq([rug])
      expect(search.exact_code_variants).to be_empty
    end
  end

  it 'puts products named with the words before those that only mention them' do
    kit = account.catalog_products.create!(name: 'Living room kit', description: 'With a gray fabric sofa',
                                           variants_attributes: [{ sku: 'KIT', price: 1 }])
    sofa.update!(product_type: 'variable', variants_attributes: [{ id: sofa.default_variant.id, name: 'Gray', options: { 'Color' => 'Gray' } }])
    allow(embedding_service).to receive(:get_embedding).and_raise(Cosmos::Llm::EmbeddingService::EmbeddingsError)

    expect(described_class.new(account: account, query: 'sofa gray').perform.to_a).to eq([sofa, kit])
  end

  it 'keeps the filters the caller applied' do
    services = account.catalog_products.where(product_type: 'service')

    expect(described_class.new(account: account, query: 'sofa', products: services).perform).to be_empty
  end

  it 'indexes name, category, brand, options and description' do
    sofa.update!(description: '<p>Soft <b>gray</b> fabric</p>', category: account.catalog_categories.create!(name: 'Living'))

    expect(described_class.search_text(sofa)).to eq('Fabric sofa. Living. Soft gray fabric')
  end
end
