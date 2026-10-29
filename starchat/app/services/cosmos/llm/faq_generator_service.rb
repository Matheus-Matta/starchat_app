class Cosmos::Llm::FaqGeneratorService < Llm::BaseOpenAiService
  def initialize(content, language = 'english', account:)
    super(account: account)
    @language = language
    @content = content
  end

  def generate
    response = @client.chat(parameters: chat_parameters)
    parse_response(response)
  rescue OpenAI::Error => e
    Rails.logger.error "LLM API Error: #{e.message}"
    []
  end

  private

  attr_reader :content, :language

  def chat_parameters
    {
      model: @model,
      response_format: { type: 'json_object' },
      messages: [
        { role: 'system', content: Cosmos::Llm::SystemPromptsService.faq_generator(@language) },
        { role: 'user', content: @content }
      ]
    }
  end

  def parse_response(response)
    content = response.dig('choices', 0, 'message', 'content')
    return [] if content.nil?

    JSON.parse(content).fetch('faqs', [])
  rescue JSON::ParserError => e
    Rails.logger.error "Error in parsing GPT processed response: #{e.message}"
    []
  rescue KeyError => e
    Rails.logger.error "Missing expected key in GPT response: #{e.message}"
    []
  end
end
