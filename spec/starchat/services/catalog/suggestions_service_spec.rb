require 'rails_helper'

RSpec.describe Catalog::SuggestionsService do
  let(:account) { create(:account) }
  let(:living) { Catalog::Category.find_or_create_by_path!(account, 'Furniture > Living room') }
  let(:sofa) { account.catalog_products.create!(name: 'Sofa', category: living, variants_attributes: [{ sku: 'SOFA', price: 2000 }]) }
  let(:assembly) { account.catalog_products.create!(name: 'Assembly', product_type: 'service', variants_attributes: [{ sku: 'MONT', price: 150 }]) }
  let(:cleaner) { account.catalog_products.create!(name: 'Cleaner', variants_attributes: [{ sku: 'CLEAN', price: 30, promotional_price: 25 }]) }

  it 'offers what matching rules suggest, priced by the rule or the item' do
    account.catalog_rules.create!(kind: 'service', suggested_product: assembly, categories: [living.parent], price: 120)
    account.catalog_rules.create!(kind: 'essential', scope: 'product', suggested_product: cleaner, products: [sofa])

    suggestions = described_class.new(product: sofa).perform

    expect(suggestions.map { |suggestion| [suggestion[:kind], suggestion[:product].name, suggestion[:price]] })
      .to contain_exactly(['service', 'Assembly', 120], ['essential', 'Cleaner', 25])
  end

  it 'uses the first matching rule by position for each offered item' do
    account.catalog_rules.create!(kind: 'service', suggested_product: assembly, categories: [living], price: 99, position: 20)
    account.catalog_rules.create!(kind: 'service', suggested_product: assembly, categories: [living], price: 80, position: 10)

    expect(described_class.new(product: sofa).perform.map { |suggestion| suggestion[:price] }).to eq([80])
  end

  it 'skips inactive rules and inactive offered items' do
    account.catalog_rules.create!(kind: 'service', suggested_product: assembly, categories: [living], active: false)
    account.catalog_rules.create!(kind: 'essential', scope: 'product', suggested_product: cleaner, products: [sofa])
    cleaner.update!(active: false)

    expect(described_class.new(product: sofa).perform).to be_empty
  end

  it 'offers nothing alongside a service' do
    account.catalog_rules.create!(kind: 'addon', scope: 'product', suggested_product: cleaner, products: [assembly])

    expect(described_class.new(product: assembly).perform).to be_empty
  end
end
