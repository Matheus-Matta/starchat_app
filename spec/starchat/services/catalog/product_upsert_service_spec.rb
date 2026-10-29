require 'rails_helper'

RSpec.describe Catalog::ProductUpsertService do
  let(:account) { create(:account) }
  let(:payload) do
    {
      reference: 'SOFA', name: 'Sofa', category: 'Furniture > Living', brand: 'Acme', image_urls: ['https://example.com/sofa.jpg'],
      variants: [{ sku: 'SOFA-G', name: 'Gray', options: { 'Color' => 'Gray' }, price: 2000, stock_quantity: 3 }]
    }
  end

  it 'creates the product with its category path, brand and variants and queues its images' do
    product = nil
    expect { product = described_class.new(account: account, attributes: payload).perform }.to have_enqueued_job(Catalog::ImageImportJob)

    expect(product.category.path).to eq('Furniture > Living')
    expect(product.brand.name).to eq('Acme')
    expect(product.default_variant.options).to eq('Color' => 'Gray')
  end

  it 'updates the product found by reference, then by SKU, changing only the keys sent' do
    product = described_class.new(account: account, attributes: payload).perform

    described_class.new(account: account, attributes: { reference: 'SOFA', name: 'Sofa XL', variants: [{ sku: 'SOFA-G', price: 1800 }] }).perform
    described_class.new(account: account, attributes: { variants: [{ sku: 'SOFA-G', stock_quantity: 9 }] }).perform

    product.reload
    expect([product.name, product.category.path]).to eq(['Sofa XL', 'Furniture > Living'])
    expect([product.default_variant.price, product.default_variant.stock_quantity]).to eq([1800, 9])
    expect(account.catalog_products.count).to eq(1)
  end

  it 'replaces kit components by SKU' do
    described_class.new(account: account, attributes: payload).perform
    kit = described_class.new(account: account, attributes: {
                                reference: 'KIT', name: 'Kit', product_type: 'kit', variants: [{ sku: 'KIT', price: 1 }],
                                kit_components: [{ sku: 'SOFA-G', quantity: 2 }]
                              }).perform

    expect(kit.kit_components.map { |component| [component.variant.sku, component.quantity] }).to eq([['SOFA-G', 2]])
    expect do
      described_class.new(account: account, attributes: { reference: 'KIT', kit_components: [{ sku: 'MISSING' }] }).perform
    end.to raise_error(ActiveRecord::RecordNotFound)
  end
end
