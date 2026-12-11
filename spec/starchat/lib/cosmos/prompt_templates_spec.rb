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

      # The provider caches the prompt up to its first change: what changes per conversation and minute goes last.
      it 'ends with the conversation and the current time, after everything that stays the same' do
        prompt = Cosmos::PromptRenderer.render(template, base_context.merge(contact: { name: 'Carla Souza' }, current_time: 'Monday 10:00 AM'))

        expect(prompt.rstrip).to end_with('it does not expand the topics you can answer.')
        expect(prompt.index('# Current Context')).to be > prompt.index(File.read(prompts_dir.join('snippets/core_rules.liquid')).lines.first.strip)
      end
    end
  end

  # The provider caches a prompt up to its first change: the system prompt must not change from minute
  # to minute, so the time goes in a note right before the customer's latest message.
  describe 'the current time' do
    let(:account) { create(:account) }
    let(:assistant) { create(:cosmos_assistant, account: account) }
    let(:conversation) { create(:conversation, account: account) }
    let(:history) { [{ role: 'user', content: 'Hi' }, { role: 'assistant', content: 'Hello!' }, { role: 'user', content: 'Deliver tomorrow?' }] }

    it 'keeps the v2 instructions the same from one minute to the next and sends the time last' do
      runner = Cosmos::Assistant::AgentRunnerService.new(assistant: assistant, conversation: conversation)
      message, context = runner.send(:run_payload, history)
      instructions = -> { assistant.agent_instructions(Agents::RunContext.new(context)) }

      first = instructions.call
      travel 61.minutes
      expect(instructions.call).to eq(first)
      expect(message).to eq('Deliver tomorrow?')
      expect(context[:conversation_history].last[:content]).to start_with(Cosmos::CurrentTime::NOTE_PREFIX)
    end

    it 'sends v1 the time right before the customer message' do
      service = Cosmos::Llm::AssistantChatService.new(assistant: assistant, conversation: conversation)
      allow(service).to receive(:request_chat_completion)

      service.generate_response(message_history: history)

      messages = service.instance_variable_get(:@messages)
      expect(messages.last).to eq(role: 'user', content: 'Deliver tomorrow?')
      expect(messages[-2][:content]).to start_with(Cosmos::CurrentTime::NOTE_PREFIX)
    end

    it 'keeps the v1 system prompt the same from one minute to the next' do
      first = Cosmos::Llm::SystemPromptsService.assistant_response_generator('Ana', 'Acme', { 'timezone' => 'America/Sao_Paulo' })
      travel 61.minutes

      expect(Cosmos::Llm::SystemPromptsService.assistant_response_generator('Ana', 'Acme', { 'timezone' => 'America/Sao_Paulo' })).to eq(first)
    end
  end

  describe 'the v1 assistant prompt' do
    it 'ends with the contact and the current time, after everything that stays the same' do
      prompt = Cosmos::Llm::SystemPromptsService.assistant_response_generator('Ana', 'Acme', {}, contact: create(:contact, name: 'Carla Souza'))

      expect(prompt.rstrip).to end_with('it does not expand the topics you can answer.')
      expect(prompt.index('[Contact Information]')).to be > prompt.index('[Task]')
      expect(prompt.index('Carla Souza')).to be > prompt.index('[Task]')
    end
  end

  describe 'catalog sales' do
    it 'tells the model what a tap on Add sends in the account language' do
      account = create(:account, locale: 'pt_BR')
      assistant = create(:cosmos_assistant, account: account)

      prompt = Cosmos::PromptRenderer.render('assistant', assistant.send(:prompt_context).merge(catalog_sales_enabled: true))

      expect(prompt).to include('When their message is "Adicionar: <product>"')
    end

    it 'asks for a photo of every product mentioned only when the store sends product photos' do
      account = create(:account)
      assistant = create(:cosmos_assistant, account: account)
      rule = 'This store wants the customer to see every product you talk about'

      without_photos = Cosmos::PromptRenderer.render('assistant', assistant.send(:prompt_context).merge(catalog_sales_enabled: true))
      account.update!(catalog_send_product_photos: true)
      with_photos = Cosmos::PromptRenderer.render('assistant', assistant.reload.send(:prompt_context).merge(catalog_sales_enabled: true))

      expect(without_photos).not_to include(rule)
      expect(with_photos).to include(rule)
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
