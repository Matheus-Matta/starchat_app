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

  it 'preserves optional variant fields omitted from an update spreadsheet' do
    variant = { sku: 'P1', name: 'Gray', price: 120, promotional_price: 90, options: { 'Color' => 'Gray' }, stock_quantity: 7 }
    product = account.catalog_products.create!(name: 'Chair', reference: 'P1', variants_attributes: [variant])
    csv = "reference,name,sku,price\nP1,Updated chair,P1,125\n"
    data_import.import_file.attach(io: StringIO.new(csv), filename: 'products.csv', content_type: 'text/csv')

    described_class.perform_now(data_import)

    expect(data_import.reload).to have_attributes(status: 'completed')
    expect(product.default_variant.reload).to have_attributes(
      name: 'Gray', price: 125, promotional_price: 90, options: { 'Color' => 'Gray' }, stock_quantity: 7
    )
  end

  it 'fails a file with duplicate normalized column headers before updating products' do
    csv = "name,sku,price, PRICE\nChair,P1,100,1\n"
    data_import.import_file.attach(io: StringIO.new(csv), filename: 'products.csv', content_type: 'text/csv')

    described_class.perform_now(data_import)

    expect(data_import.reload).to have_attributes(status: 'failed', processing_errors: I18n.t('errors.catalog.import.duplicate_column'))
    expect(account.catalog_products).to be_empty
  end

  it 'fails a bilingual workbook with two product worksheets instead of silently ignoring one' do
    book = Axlsx::Package.new
    %w[Products Produtos].each_with_index do |name, index|
      book.workbook.add_worksheet(name: name) do |sheet|
        sheet.add_row(%w[name sku price])
        sheet.add_row(['Chair', "P#{index}", 100])
      end
    end
    data_import.import_file.attach(
      io: book.to_stream, filename: 'products.xlsx', content_type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
    )

    described_class.perform_now(data_import)

    expect(data_import.reload).to have_attributes(status: 'failed', processing_errors: include('Produtos'))
    expect(account.catalog_products).to be_empty
  end

  it 'does not mark the import complete before its error report is attached' do
    csv = "name,sku,price\nChair,P1,100\nBroken,P2,abc\n"
    data_import.import_file.attach(io: StringIO.new(csv), filename: 'products.csv', content_type: 'text/csv')
    report = data_import.failed_records
    allow(data_import).to receive(:failed_records).and_return(report)
    allow(report).to receive(:attach).and_raise(IOError, 'storage unavailable')

    expect { described_class.perform_now(data_import) }.to raise_error(IOError)
    expect(data_import.reload).to be_processing

    allow(report).to receive(:attach).and_call_original
    described_class.perform_now(data_import)

    expect(data_import.reload).to have_attributes(status: 'completed_with_errors', processed_records: 1)
    expect(report.download).to include('Broken')
    expect(account.catalog_products.count).to eq(1)
  end

  it 'does not replay a finished import and overwrite subsequent catalog edits' do
    csv = "name,sku,price\nChair,P1,100\n"
    data_import.import_file.attach(io: StringIO.new(csv), filename: 'products.csv', content_type: 'text/csv')
    stale_import = DataImport.find(data_import.id)
    described_class.perform_now(data_import)
    variant = account.catalog_variants.find_by!(sku: 'P1')
    variant.update!(price: 180)

    described_class.perform_now(stale_import)

    expect(variant.reload.price).to eq(180)
    expect(data_import.reload).to have_attributes(status: 'completed', processed_records: 1)
  end
end
