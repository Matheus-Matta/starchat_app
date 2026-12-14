module Starchat::MessageTemplates::HookExecutionService
  private

  def trigger_templates
    ::MessageTemplates::Template::OutOfOffice.new(conversation: conversation).perform if should_send_out_of_office_message?
    ::MessageTemplates::Template::Greeting.new(conversation: conversation).perform if should_send_greeting?
    ::MessageTemplates::Template::EmailCollect.new(conversation: conversation).perform if inbox.enable_email_collect && should_send_email_collect?

    return unless should_process_cosmos_response?
    # A conversation Cosmos took before it switched to supervision only goes to the agents.
    return conversation.bot_handoff! if inbox.cosmos_assistant.supervision_only?

    unless inbox.cosmos_active?
      Rails.logger.info "[Cosmos] Inbox #{inbox.id} not active. Handoff."
      return perform_handoff
    end

    Rails.logger.info "[Cosmos] Scheduling response for conv #{conversation.id}" if Rails.env.development?
    Cosmos::Conversation::ResponseSchedulerService.new(message: message).perform
  end

  def should_process_cosmos_response?
    # Logic:
    # 1. Incoming message
    # 2. Assistant present
    # 3. Conversation must be Pending (Standard behavior)

    is_incoming = message.incoming?
    has_assistant = inbox.cosmos_assistant.present?
    is_pending = conversation.pending?

    is_pending && is_incoming && has_assistant
  end

  def perform_handoff
    return unless conversation.pending?

    Rails.logger.info("Cosmos limit exceeded handoff: #{conversation.id}")
    conversation.messages.create!(
      message_type: :outgoing,
      account_id: conversation.account.id,
      inbox_id: conversation.inbox.id,
      content: I18n.with_locale(conversation.account.locale) { I18n.t('conversations.cosmos.limit_handoff') }
    )
    conversation.bot_handoff!
  end
end
