# Talks to the Typebot Chat API of a published bot: https://docs.typebot.io/api-reference/chat/start-chat
# The host comes from the account's settings, so requests go through SafeFetch, which refuses private networks.
class Integrations::Typebot::Client
  class SessionNotFound < StandardError; end

  # Typebot answers once its server-side blocks ran, AI completions included, and moves the session on even if
  # nobody waits for the reply.
  TIMEOUT = 60
  # Text bubbles come as markdown, which the WhatsApp renderer turns into WhatsApp formatting.
  TEXT_FORMAT = 'markdown'.freeze

  def initialize(settings)
    @api_host = settings.fetch('api_host').chomp('/')
    @public_id = settings.fetch('public_id')
  end

  # The first message answers a flow that starts with an input, as in Typebot's own WhatsApp integration.
  def start_chat(prefilled_variables, message)
    post("/api/v1/typebots/#{@public_id}/startChat",
         { prefilledVariables: prefilled_variables, message: message, textBubbleContentFormat: TEXT_FORMAT }.compact)
  end

  def continue_chat(session_id, message)
    post("/api/v1/sessions/#{session_id}/continueChat", { message: message, textBubbleContentFormat: TEXT_FORMAT })
  rescue SafeFetch::HttpError => e
    # Typebot answers an unknown or expired session with 404.
    raise SessionNotFound, e.message if e.message.start_with?('404')

    raise
  end

  private

  def post(path, body)
    SafeFetch.fetch(
      "#{@api_host}#{path}",
      method: :post, body: body.to_json, headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json' },
      read_timeout: TIMEOUT, allowed_content_type_prefixes: [], allowed_content_types: ['application/json']
    ) { |result| JSON.parse(result.tempfile.read) }
  end
end
