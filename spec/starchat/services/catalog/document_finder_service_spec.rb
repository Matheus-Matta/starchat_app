require 'rails_helper'

RSpec.describe Catalog::DocumentFinderService do
  let(:account) { create(:account) }
  let(:contact) { create(:contact, account: account, phone_number: '+5511999990000') }
  let(:conversation) { create(:conversation, account: account, contact: contact) }

  it 'takes a valid document from an attribute that holds one' do
    contact.update!(custom_attributes: { 'CPF' => '529.982.247-25' })

    expect(described_class.new(contact: contact).perform).to eq('52998224725')
  end

  it 'takes the latest document the customer wrote as one' do
    create(:message, conversation: conversation, sender: contact, message_type: :incoming, content: 'meu cpf é 52998224725')
    create(:message, conversation: conversation, sender: contact, message_type: :incoming, content: 'CNPJ da empresa: 11.222.333/0001-81')

    expect(described_class.new(contact: contact).perform).to eq('11222333000181')
  end

  it 'keeps the final correction when a message mixes formatted and unformatted documents' do
    create(:message, conversation: conversation, sender: contact, message_type: :incoming, content: 'CPF 52998224725, corrigindo: 11.222.333/0001-81')

    expect(described_class.new(contact: contact).perform).to eq('11222333000181')
  end

  it 'uses the customer message timestamp when historical messages arrive later' do
    create(:message, conversation: conversation, sender: contact, message_type: :incoming, content: 'CNPJ 11.222.333/0001-81')
    create(:message, conversation: conversation, sender: contact, message_type: :incoming, content: 'CPF 529.982.247-25', created_at: 1.hour.ago)

    expect(described_class.new(contact: contact).perform).to eq('11222333000181')
  end

  it 'ignores bare numbers without a document word, invalid ones and the phone number' do
    create(:message, conversation: conversation, sender: contact, message_type: :incoming, content: 'liga no 52998224725')
    create(:message, conversation: conversation, sender: contact, message_type: :incoming, content: 'cpf 529.982.247-24')
    contact.update!(custom_attributes: { 'documento' => '52998224725' }, phone_number: '+5552998224725')

    expect(described_class.new(contact: contact).perform).to be_nil
  end
end
