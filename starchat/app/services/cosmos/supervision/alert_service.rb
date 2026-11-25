# Tells the account admins, without them asking, that an agent message broke the supervision rules:
# a message in each admin's supervision thread in Copilot, where they can ask Cosmos about it, which
# their dashboard also shows at once on screen (`popup`), and a notification in the bell.
class Cosmos::Supervision::AlertService
  EXCERPT_LENGTH = 300

  def initialize(message:, assistant:, review:)
    @message = message
    @assistant = assistant
    @review = review
  end

  def perform
    recipients.each do |admin|
      thread = supervision_thread(admin)
      thread.copilot_messages.create!(message_type: :assistant, message: { content: alert_content, supervision: alert_details })
      notify(admin) if assistant.supervision_option?(:supervision_bell)
    end
  end

  private

  attr_reader :message, :assistant, :review

  delegate :account, :conversation, to: :message

  def agent = message.sender

  # What the dashboard needs to warn the admin on screen and link to the conversation.
  def alert_details
    { conversation_id: conversation.display_id, agent_name: agent.name, popup: assistant.supervision_option?(:supervision_popup) }
  end

  def notify(admin)
    NotificationBuilder.new(notification_type: 'cosmos_supervision_alert', user: admin, account: account,
                            primary_actor: conversation, secondary_actor: agent).perform
  end

  # An admin who wrote the message is not told about it.
  def recipients
    account.administrators.where.not(id: agent.id)
  end

  def supervision_thread(admin)
    account.copilot_threads.type_supervision.find_or_create_by!(user: admin, assistant: assistant) do |thread|
      thread.title = translate('thread_title')
    end
  end

  def alert_content
    lines = [translate('alert_heading', agent: agent.name, display_id: conversation.display_id, url: conversation_url), '',
             "> #{message.content.to_s.squish.truncate(EXCERPT_LENGTH)}", '', "**#{translate('broken_rules')}**"]
    lines += review[:violations].map { |violation| "- **#{violation[:rule]}**: #{violation[:explanation]}" }
    lines += ['', "**#{translate('better_reply')}** #{review[:better_reply]}"] if review[:better_reply].present?
    lines.join("\n")
  end

  def conversation_url
    "#{ENV.fetch('FRONTEND_URL', '')}/app/accounts/#{account.id}/conversations/#{conversation.display_id}"
  end

  def translate(key, **)
    I18n.with_locale(account.locale) { I18n.t("cosmos.supervision.#{key}", **) }
  end
end
