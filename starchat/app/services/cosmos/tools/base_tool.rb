# RubyLLM tool base for the Copilot workflow tools. The other Copilot tools keep Cosmos::Tools::BaseService.
class Cosmos::Tools::BaseTool < RubyLLM::Tool
  prepend Cosmos::Tools::Instrumentation

  attr_accessor :assistant

  def initialize(assistant, user: nil)
    @assistant = assistant
    @user = user
    super()
  end

  def active?
    true
  end

  private

  # Same rule as Cosmos::Tools::BaseService: custom roles grant by permission, admins and agents get every tool.
  def user_has_permission(permission)
    return false if @user.blank?

    account_user = AccountUser.find_by(account_id: @assistant.account_id, user_id: @user.id)
    return false if account_user.blank?
    return account_user.permission?(permission) if account_user.custom_role_id.present?

    true
  end
end
