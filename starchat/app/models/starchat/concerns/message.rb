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
  end
end
