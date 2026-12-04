module Starchat::Concerns::Message
  extend ActiveSupport::Concern

  included do
    # Messages that should start or invalidate a Cosmos response. Scheduling and the
    # freshness checks the tools run share this scope, so an email auto reply arriving
    # mid-run cannot cancel a response that is already being generated.
    scope :cosmos_response_triggering, lambda {
      incoming.joins(:inbox).where(
        "((messages.content_attributes #>> '{}')::jsonb -> 'email' ->> 'auto_reply') IS DISTINCT FROM 'true' OR " \
        "(messages.content_type != :incoming_email AND inboxes.channel_type != 'Channel::Email')",
        incoming_email: content_types[:incoming_email]
      )
    }

    include ConversationMonitors::MessageTracking

    before_create :mark_for_translation, if: :translation_enabled?
  end

  private

  def mark_for_translation
    content_attributes['translation_pending'] = true
  end

  # Bots and automations already write in the contact language.
  def translation_enabled?
    account.auto_translate_enabled? && content.present? && !private? && (template? || translatable_agent_reply?)
  end

  # Forwarded messages and WhatsApp templates must go out exactly as they are.
  def translatable_agent_reply?
    outgoing? && sender.is_a?(User) && text? && content_attributes['forwarded_message_id'].blank? &&
      additional_attributes.to_h['template_params'].blank?
  end
end
