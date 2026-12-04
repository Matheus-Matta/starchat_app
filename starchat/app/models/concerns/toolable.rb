module Concerns::Toolable
  extend ActiveSupport::Concern

  # Isolated namespace for user-defined custom tool classes.
  # Keeps them separate from built-in classes in Cosmos::Tools (e.g., HttpTool).
  module CustomTools; end

  # A parameter with a source is filled by Starchats from what the customer verified, so the model does not see it.
  # The base class says whether the model fills it instead, for runs where an admin or an agent is the user.
  # Builds the customer-facing tool unless told otherwise, so a caller that does not choose gets the gate
  def tool(assistant, base_class: Cosmos::Tools::PublicHttpTool, **)
    custom_tool_record = self
    class_name = custom_tool_record.slug.underscore.camelize

    # Always create a fresh class to reflect current metadata
    tool_class = Class.new(base_class) do
      description custom_tool_record.description

      # Override name to use the slug directly, avoiding the namespace prefix
      # that RubyLLM's default normalization would produce (e.g., "cosmos--tools--custom_dog_facts").
      define_method(:name) { custom_tool_record.slug }

      custom_tool_record.param_schema.each do |param_def|
        next if param_def['source'].present? && !base_class.model_fills_verified_values?

        parameter param_def['name'].to_sym,
                  type: param_def['type'],
                  description: param_def['description'],
                  required: param_def['source'].present? || param_def.fetch('required', true)
      end
    end

    # Register the dynamically created class as a constant in the Cosmos::Tools namespace.
    # This is required because RubyLLM's Tool base class derives the tool name from the class name
    # (via Class#name). Anonymous classes created with Class.new have no name and return empty strings,
    # which causes "Invalid 'tools[].function.name': empty string" errors from the LLM API.
    # By setting it as a constant, the class gets a proper name (e.g., "Cosmos::Tools::CatFactLookup")
    # which RubyLLM extracts and normalizes to "cat-fact-lookup" for the LLM API.
    # We refresh the constant on each call to ensure tool metadata changes are reflected.
    Cosmos::Tools.send(:remove_const, class_name) if Cosmos::Tools.const_defined?(class_name, false)
    Cosmos::Tools.const_set(class_name, tool_class)

    tool_class.new(assistant, self, **)
  end

  # Values come from the model, so each is URL-encoded: it can't add path segments or query
  # parameters. The scheme and host take no template (SafeEndpointValidatable).
  def build_request_url(params)
    return endpoint_url if endpoint_url.blank? || (endpoint_url.exclude?('{{') && endpoint_url.exclude?('{%'))

    render_template(endpoint_url, escape_values(params) { |value| ERB::Util.url_encode(value.to_s) })
  end

  # Values come from the model, so strings are JSON-escaped: they can't close the quotes
  # around them in the template and add fields.
  def build_request_body(params)
    return nil if request_template.blank?

    render_template(request_template, escape_values(params) { |value| value.is_a?(String) ? value.to_json[1...-1] : value })
  end

  def build_auth_headers
    return {} if auth_none?

    case auth_type
    when 'bearer'
      { 'Authorization' => "Bearer #{auth_config['token']}" }
    when 'api_key'
      # Header is the default placement; an api_key explicitly bound to the query string
      # must not also be sent as a header.
      (auth_config['location'].presence || 'header') == 'header' ? { auth_config['name'] => auth_config['key'] } : {}
    else
      {}
    end
  end

  def build_basic_auth_credentials
    return nil unless auth_type == 'basic'

    [auth_config['username'], auth_config['password']]
  end

  def build_metadata_headers(state)
    {}.tap do |headers|
      add_base_headers(headers, state)
      add_conversation_headers(headers, state[:conversation]) if state[:conversation]
      add_contact_headers(headers, state[:contact]) if state[:contact]
      add_contact_inbox_headers(headers, state[:contact_inbox])
    end
  end

  def add_base_headers(headers, state)
    headers['X-Starchats-Account-Id'] = state[:account_id].to_s if state[:account_id]
    headers['X-Starchats-Assistant-Id'] = state[:assistant_id].to_s if state[:assistant_id]
    headers['X-Starchats-Tool-Slug'] = slug if slug.present?
  end

  def add_conversation_headers(headers, conversation)
    headers['X-Starchats-Conversation-Id'] = conversation[:id].to_s if conversation[:id]
    headers['X-Starchats-Conversation-Display-Id'] = conversation[:display_id].to_s if conversation[:display_id]
  end

  def add_contact_headers(headers, contact)
    headers['X-Starchats-Contact-Id'] = contact[:id].to_s if contact[:id]
    headers['X-Starchats-Contact-Email'] = contact[:email].to_s if contact[:email].present?
    headers['X-Starchats-Contact-Phone'] = contact[:phone_number].to_s if contact[:phone_number].present?
  end

  def add_contact_inbox_headers(headers, contact_inbox)
    headers['X-Starchats-Contact-Inbox-Id'] = contact_inbox[:id].to_s if contact_inbox&.[](:id)
    headers['X-Starchats-Contact-Inbox-Verified'] = (contact_inbox&.[](:hmac_verified) || false).to_s
  end

  def format_response(raw_response_body)
    return raw_response_body if response_template.blank?

    response_data = parse_response_body(raw_response_body)
    render_template(response_template, { 'response' => response_data, 'r' => response_data })
  end

  private

  # Escapes every value the model sent, also inside array and object parameters, keeping
  # their shape so a template can still read `{{ obj.field }}`.
  def escape_values(value, &)
    case value
    when Hash then value.transform_values { |item| escape_values(item, &) }
    when Array then value.map { |item| escape_values(item, &) }
    else yield value
    end
  end

  # Syntax errors fail the call. Missing variables render as nil, so templates can branch on optional
  # params and response fields ({% if response.error %}, | default:). strict_variables would not fail
  # the call here, since render does not raise, but it blanks any block that looks up a missing key.
  def render_template(template, context)
    liquid_template = Liquid::Template.parse(template, error_mode: :strict)
    liquid_template.render(context.deep_stringify_keys, registers: {}, strict_filters: true)
  rescue Liquid::SyntaxError => e
    Rails.logger.error("Liquid template error: #{e.message}")
    raise "Template rendering failed: #{e.message}"
  end

  def parse_response_body(body)
    JSON.parse(body)
  rescue JSON::ParserError
    body
  end
end
