require 'rails_helper'

# Renders the real prompt templates: Liquid prints a missing snippet or variable as text
# instead of failing, so only the rendered prompt shows such a mistake.
RSpec.describe 'Cosmos prompt templates' do
  let(:prompts_dir) { Rails.root.join('starchat/lib/cosmos/prompts') }
  let(:base_context) { { name: 'Ana', description: 'Helps customers', response_guidelines: [], guardrails: [], scenarios: [], tools: [] } }

  it 'has every snippet the templates render' do
    templates = Dir[prompts_dir.join('**/*.liquid')].map { |path| File.read(path) }
    snippets = templates.flat_map { |template| template.scan(/\{%-?\s*render\s+'([^']+)'/).flatten }.uniq

    expect(snippets.reject { |snippet| prompts_dir.join('snippets', "#{snippet}.liquid").exist? }).to be_empty
  end

  # Liquid has no `||`: a condition only reads its first variable and an output never shows the fallback.
  it 'uses `or` and the default filter instead of ||' do
    expect(Dir[prompts_dir.join('**/*.liquid')].select { |path| File.read(path).include?('||') }).to be_empty
  end

  it 'fills in what the contact left blank' do
    prompt = Cosmos::PromptRenderer.render('assistant', base_context.merge(contact: { name: 'Carla Souza', email: nil }))

    expect(prompt).to include('- Email: None')
  end

  %w[assistant scenario copilot_reply_suggestion].each do |template|
    describe template do
      it 'tells the model about the campaign the customer is replying to' do
        prompt = Cosmos::PromptRenderer.render(template, base_context.merge(campaign: { id: 1, title: 'Black Friday', message: '50% off today' }))

        expect(prompt).to include('Black Friday', '50% off today')
        expect(prompt).not_to include('Liquid error')
      end

      it 'shows the contact even when there is no conversation' do
        prompt = Cosmos::PromptRenderer.render(template, base_context.merge(contact: { name: 'Carla Souza' }))

        expect(prompt).to include('Current Context', 'Carla Souza')
      end

      it 'leaves the context out when there is none' do
        expect(Cosmos::PromptRenderer.render(template, base_context)).not_to include('Current Context')
      end
    end
  end

  describe 'catalog sales' do
    it 'tells the model what a tap on Add sends in the account language' do
      account = create(:account, locale: 'pt_BR')
      assistant = create(:cosmos_assistant, account: account)

      prompt = Cosmos::PromptRenderer.render('assistant', assistant.send(:prompt_context).merge(catalog_sales_enabled: true))

      expect(prompt).to include('When their message is "Adicionar: <product>"')
    end
  end

  describe 'scenario handoff back to the assistant' do
    it 'names the tool the assistant agent really has, also with accents in its name' do
      assistant = create(:cosmos_assistant, name: 'Assistente São Paulo')
      scenario = create(:cosmos_scenario, assistant: assistant, account: assistant.account)

      prompt = Cosmos::PromptRenderer.render('scenario', scenario.prompt_context)

      expect(prompt).to include('`handoff_to_assistente_sao_paulo`')
      expect(Agents::Helpers::NameNormalizer.to_tool_name(assistant.agent.name)).to eq('assistente_sao_paulo')
    end
  end
end
