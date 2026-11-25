require 'rails_helper'

RSpec.describe 'Catalog spreadsheet' do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:other_account) { create(:account) }
  let(:file) { Tempfile.new(['catalog', '.xlsx']) }
  let(:counts) do
    lambda do |target|
      [target.catalog_categories.count, target.catalog_brands.count, target.catalog_products.goods.count, target.catalog_products.services.count,
       target.catalog_variants.count, target.catalog_rules.count, target.catalog_freight_tables.count,
       Catalog::FreightZipRange.where(freight_table: target.catalog_freight_tables).count]
    end
  end

  before do
    category = Catalog::Category.find_or_create_by_path!(account, 'Móveis > Sala')
    sofa = account.catalog_products.create!(name: 'Sofá', reference: 'SOFA', product_type: 'variable', category: category,
                                            brand: account.catalog_brands.create!(name: 'Casa Viva'), variants_attributes: [
                                              { sku: 'SOFA-CZ', name: 'Cinza', options: { 'Cor' => 'Cinza' }, price: 2499, promotional_price: 2299 },
                                              { sku: 'SOFA-AZ', name: 'Azul', options: { 'Cor' => 'Azul' }, price: 2599 }
                                            ])
    assembly = account.catalog_products.create!(name: 'Montagem', product_type: 'service', variants_attributes: [{ sku: 'MONT', price: 150 }])
    account.catalog_rules.create!(kind: 'service', scope: 'product', suggested_product: assembly, products: [sofa], price: 120)
    account.catalog_freight_tables.create!(name: 'Transportadora', lead_days: 5, zip_ranges_attributes: [
                                             { zip_start: '01000000', zip_end: '09999999', value: 39.9, label: 'Grande SP' }
                                           ])
    account.catalog_freight_tables.create!(name: 'Entrega própria', kind: 'distance', origin_zip: '01001000', price_per_km: 2.5)
    file.binmode
    file.write(Catalog::WorkbookExportService.new(account: account).perform)
    file.flush
  end

  it 'exports one tab per kind, in the account language' do
    expect(Roo::Spreadsheet.open(file.path, extension: :xlsx).sheets)
      .to eq(['Categorias', 'Marcas', 'Produtos', 'Serviços', 'Regras', 'Frete', 'Faixas de frete'])
  end

  it 'imports its own export back without duplicating anything' do
    before_import = counts.call(account)

    failed = Catalog::WorkbookImportService.new(account: account, path: file.path, extension: :xlsx).perform

    expect(failed).to be_empty
    expect(counts.call(account)).to eq(before_import)
  end

  it 'builds the same catalog in another account' do
    failed = Catalog::WorkbookImportService.new(account: other_account, path: file.path, extension: :xlsx).perform

    expect(failed).to be_empty
    expect(counts.call(other_account)).to eq(counts.call(account))
    sofa = other_account.catalog_products.find_by!(reference: 'SOFA')
    expect([sofa.category.path, sofa.brand.name, sofa.variants.find_by!(sku: 'SOFA-CZ').promotional_price])
      .to eq(['Móveis > Sala', 'Casa Viva', 2299])
    expect(other_account.catalog_rules.first).to have_attributes(kind: 'service', price: 120)
    expect(other_account.catalog_freight_tables.find_by!(name: 'Transportadora').zip_ranges.first)
      .to have_attributes(zip_start: '01000000', value: 39.9, label: 'Grande SP')
  end

  it 'reports the rows it could not import, with their tab' do
    book = Axlsx::Package.new
    book.workbook.add_worksheet(name: 'Faixas de frete') do |sheet|
      sheet.add_row(%w[table zip_start zip_end value])
      sheet.add_row(%w[Inexistente 01000000 01999999 10], types: :string)
    end
    book.serialize(file.path)

    failed = Catalog::WorkbookImportService.new(account: account, path: file.path, extension: :xlsx).perform

    expect(failed.map { |row| row.values_at('sheet', 'table') }).to eq([['Faixas de frete', 'Inexistente']])
  end
end
