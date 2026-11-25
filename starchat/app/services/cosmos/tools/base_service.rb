class Cosmos::Tools::BaseService
  attr_accessor :assistant

  def initialize(assistant, user: nil)
    @assistant = assistant
    @user = user
  end

  def name
    raise NotImplementedError, "#{self.class} must implement name"
  end

  def description
    raise NotImplementedError, "#{self.class} must implement description"
  end

  def parameters
    raise NotImplementedError, "#{self.class} must implement parameters"
  end

  def execute(arguments)
    raise NotImplementedError, "#{self.class} must implement execute"
  end

  # RubyLLM runs a registered tool through #call; #execute reads string keys.
  def call(arguments)
    execute(arguments.to_h.stringify_keys)
  end

  def params_schema
    RubyLLM::Utils.deep_stringify_keys(parameters)
  end

  def provider_params
    {}
  end

  def to_registry_format
    {
      type: 'function',
      function: {
        name: name,
        description: description,
        parameters: parameters
      }
    }
  end

  def active?
    true
  end

  private

  def user_has_permission(permission)
    return false if @user.blank?

    account_user = AccountUser.find_by(account_id: @assistant.account_id, user_id: @user.id)
    return false if account_user.blank?
    return account_user.permission?(permission) if account_user.custom_role_id.present?

    # Without a custom role, admins and agents use every Copilot tool: the conversation tools
    # already return only the conversations the user can open (Cosmos::Copilot::ConversationAccess).
    true
  end
end
