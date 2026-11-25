require 'rails_helper'

RSpec.describe Cosmos::ChatResponseHelper do
  let(:assistant) { create(:cosmos_assistant) }

  let(:helper) do
    Class.new(Llm::BaseAiService) do
      include Cosmos::ChatResponseHelper

      def initialize(assistant) # rubocop:disable Lint/MissingSuper
        @assistant = assistant
      end

      def feature_name
        'assistant'
      end
    end.new(assistant)
  end

  def parse(content)
    helper.send(:parse_json_response, content)
  end

  it 'reads a JSON answer, also inside a code fence' do
    expect(parse("```json\n{\"response\": \"Hello\"}\n```")).to eq('response' => 'Hello')
  end

  it 'keeps a plain-text answer as the assistant reply instead of handing off' do
    expect(parse('Our store opens at 9am.')).to eq('response' => 'Our store opens at 9am.')
  end

  it 'keeps plain text in the persistable Copilot content field' do
    allow(helper).to receive(:feature_name).and_return('copilot')

    expect(parse('Our store opens at 9am.')).to eq('content' => 'Our store opens at 9am.')
  end

  it 'never turns broken JSON into a reply the customer would see' do
    expect(parse('{"response": "Hel')).not_to have_key('response')
  end

  it 'discards JSON with an unexpected top-level type' do
    ['null', 'true', '42', '"hello"', '[{"response":"hello"}]'].each do |content|
      expect(parse(content)).to eq({})
    end
  end
end
