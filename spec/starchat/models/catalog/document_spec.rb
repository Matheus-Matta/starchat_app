require 'rails_helper'

RSpec.describe Catalog::Document do
  it 'accepts CPF and CNPJ only with valid check digits, however they are typed' do
    expect(%w[529.982.247-25 52998224725 11.222.333/0001-81].map { |value| described_class.valid?(value) }).to all(be true)
    expect(%w[529.982.247-24 111.111.111-11 1234 11.222.333/0001-80].map { |value| described_class.valid?(value) }).to all(be false)
  end

  it 'formats and tells the person type' do
    expect(described_class.format('52998224725')).to eq('529.982.247-25')
    expect(described_class.format('11222333000181')).to eq('11.222.333/0001-81')
    expect(described_class.person_type('11222333000181')).to eq('company')
  end
end
