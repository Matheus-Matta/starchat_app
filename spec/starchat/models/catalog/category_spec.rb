require 'rails_helper'

RSpec.describe Catalog::Category do
  let(:account) { create(:account) }

  it 'finds or creates every level of a path' do
    living = described_class.find_or_create_by_path!(account, 'Furniture > Living room')

    expect(living.path).to eq('Furniture > Living room')
    expect(described_class.find_or_create_by_path!(account, 'furniture > living room')).to eq(living)
    expect(account.catalog_categories.count).to eq(2)
  end

  it 'returns descendants down to three levels' do
    leaf = described_class.find_or_create_by_path!(account, 'A > B > C > D > E')
    root = account.catalog_categories.find_by(name: 'A')

    names = account.catalog_categories.where(id: described_class.with_descendant_ids([root.id])).pluck(:name)
    expect(names).to contain_exactly('A', 'B', 'C', 'D')
    expect(names).not_to include(leaf.name)
  end

  it 'does not accept itself or a descendant as parent' do
    child = described_class.find_or_create_by_path!(account, 'Parent > Child')
    parent = child.parent

    parent.parent = child
    expect(parent).not_to be_valid
  end

  it 'cannot be deleted while it has subcategories' do
    child = described_class.find_or_create_by_path!(account, 'Parent > Child')

    expect(child.parent.destroy).to be(false)
  end
end
