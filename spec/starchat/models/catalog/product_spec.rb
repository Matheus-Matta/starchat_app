require 'rails_helper'

RSpec.describe Catalog::Product do
  let(:account) { create(:account) }

  it 'marks the first variant as default when none is' do
    product = account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'SOFA-A', price: 10 }, { sku: 'SOFA-B', price: 12 }])

    expect(product.variants.map(&:is_default)).to eq([true, false])
  end

  it 'requires at least one variant and exactly one default' do
    expect(account.catalog_products.new(name: 'Empty')).not_to be_valid

    product = account.catalog_products.new(name: 'Two defaults', variants_attributes: [
                                             { sku: 'A', price: 1, is_default: true }, { sku: 'B', price: 1, is_default: true }
                                           ])
    expect(product).not_to be_valid
    expect(product.errors[:variants]).to be_present
  end

  it 'rejects a category from another account' do
    other_category = create(:account).catalog_categories.create!(name: 'Other')
    product = account.catalog_products.new(name: 'Sofa', category: other_category, variants_attributes: [{ sku: 'S', price: 1 }])

    expect(product).not_to be_valid
    expect(product.errors[:category]).to be_present
  end

  it 'sums active variant stock, derives kit stock from its components and keeps none for services' do
    shirt = account.catalog_products.create!(name: 'Shirt', product_type: 'variable', variants_attributes: [
                                               { sku: 'S-M', price: 10, stock_quantity: 4 }, { sku: 'S-G', price: 10, stock_quantity: 3 },
                                               { sku: 'S-P', price: 10, stock_quantity: 9, active: false }
                                             ])
    kit = account.catalog_products.create!(name: 'Kit', product_type: 'kit', variants_attributes: [{ sku: 'KIT', price: 30 }])
    kit.kit_components.create!(variant: shirt.variants.find_by(sku: 'S-M'), quantity: 2)
    service = account.catalog_products.create!(name: 'Assembly', product_type: 'service', variants_attributes: [{ sku: 'MONT', price: 5 }])

    expect(shirt.stock_quantity).to eq(7)
    expect(kit.reload.stock_quantity).to eq(2)
    expect(service.stock_quantity).to be_nil
  end

  it 'searches by name, reference and SKU' do
    account.catalog_products.create!(name: 'Blue sofa', reference: 'REF-1', variants_attributes: [{ sku: 'SKU-XYZ', price: 1 }])

    expect(account.catalog_products.search('sofa').count).to eq(1)
    expect(account.catalog_products.search('ref-1').count).to eq(1)
    expect(account.catalog_products.search('xyz').count).to eq(1)
    expect(account.catalog_products.search('chair').count).to eq(0)
  end

  it 'indexes the product for semantic search when Cosmos is enabled' do
    account.enable_features!('cosmos_integration')

    expect { account.catalog_products.create!(name: 'Sofa', variants_attributes: [{ sku: 'S', price: 1 }]) }
      .to have_enqueued_job(Catalog::ProductEmbeddingJob)
  end
end
