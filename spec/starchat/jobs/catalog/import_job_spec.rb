require 'rails_helper'

RSpec.describe Catalog::ImportJob do
  let(:account) { create(:account) }
  let(:data_import) { account.data_imports.create!(data_type: 'catalog_products') }

  it 'imports the sample spreadsheet into products, variants, services and kits' do
    data_import.import_file.attach(io: Rails.public_path.join('downloads/import-catalog-products-sample.csv').open,
                                   filename: 'products.csv', content_type: 'text/csv')

    described_class.perform_now(data_import)

    expect(data_import.reload).to have_attributes(status: 'completed', total_records: 5, processed_records: 5)
    shirt = account.catalog_products.find_by(reference: 'CAM-01')
    expect(shirt.variants.map(&:options)).to contain_exactly({ 'Size' => 'M', 'Color' => 'Blue' }, { 'Size' => 'G', 'Color' => 'Blue' })
    expect(shirt.category.path).to eq('Clothing > T-shirts')
    expect(account.catalog_products.find_by(reference: 'KIT-SALA').kit_components.count).to eq(2)
    expect(account.catalog_products.services.pluck(:reference)).to eq(['MONT-01'])
  end

  it 'reads Brazilian decimals and reports the rows that failed' do
    csv = "reference,name,sku,price,stock_quantity\nP1,Chair,P1,\"1.234,50\",2\nP2,Broken,P2,abc,1\n"
    data_import.import_file.attach(io: StringIO.new(csv), filename: 'products.csv', content_type: 'text/csv')

    described_class.perform_now(data_import)

    expect(account.catalog_variants.find_by(sku: 'P1').price).to eq(1234.5)
    expect(data_import.reload).to have_attributes(status: 'completed_with_errors', processed_records: 1)
    expect(data_import.failed_records.download).to include('Broken')
  end
end
