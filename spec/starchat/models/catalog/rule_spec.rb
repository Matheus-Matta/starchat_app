require 'rails_helper'

RSpec.describe Catalog::Rule do
  let(:account) { create(:account) }
  let(:category) { account.catalog_categories.create!(name: 'Furniture') }
  let(:sofa) { account.catalog_products.create!(name: 'Sofa', category: category, variants_attributes: [{ sku: 'SOFA', price: 2000 }]) }
  let(:service) { account.catalog_products.create!(name: 'Assembly', product_type: 'service', variants_attributes: [{ sku: 'MONT', price: 150 }]) }
  let(:cleaner) { account.catalog_products.create!(name: 'Cleaner', variants_attributes: [{ sku: 'CLEAN', price: 30 }]) }

  it 'only offers services through service rules' do
    expect(account.catalog_rules.new(kind: 'service', suggested_product: cleaner, categories: [category])).not_to be_valid
    expect(account.catalog_rules.new(kind: 'addon', suggested_product: service, categories: [category])).not_to be_valid
    expect(account.catalog_rules.new(kind: 'service', suggested_product: service, categories: [category])).to be_valid
  end

  it 'needs criteria so it never applies to the whole catalog' do
    expect(account.catalog_rules.new(kind: 'addon', suggested_product: cleaner, scope: 'category')).not_to be_valid
    expect(account.catalog_rules.new(kind: 'addon', suggested_product: cleaner, scope: 'category', price_min: 100)).to be_valid
    expect(account.catalog_rules.new(kind: 'addon', suggested_product: cleaner, scope: 'product')).not_to be_valid
  end

  it 'rejects records from another account' do
    other_category = create(:account).catalog_categories.create!(name: 'Other')

    expect(account.catalog_rules.new(kind: 'addon', suggested_product: cleaner, categories: [other_category])).not_to be_valid
  end

  it 'applies by category and price range, or by chosen products' do
    by_price = account.catalog_rules.create!(kind: 'addon', suggested_product: cleaner, categories: [category], price_min: 2500)
    by_product = account.catalog_rules.create!(kind: 'addon', scope: 'product', suggested_product: cleaner, products: [sofa])

    expect(by_price.applies_to?(sofa, Set[category.id])).to be(false)
    expect(by_product.applies_to?(sofa, Set.new)).to be(true)
  end
end
