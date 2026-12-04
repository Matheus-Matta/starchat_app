# The current time goes to the model as a note right before the customer's latest message, not in the
# system prompt: the prompt and the history before the note then stay the same from turn to turn, so
# the provider bills them as cached input. The system prompt only says how to read the note.
module Cosmos::CurrentTime
  NOTE_PREFIX = '[Current time note, not written by the customer]'.freeze

  def self.note(timezone)
    zone = ActiveSupport::TimeZone[timezone] if timezone.present?
    time = zone ? Time.current.in_time_zone(zone) : Time.current
    "#{NOTE_PREFIX} #{time.strftime('%A, %B %d, %Y %I:%M %p %Z')}"
  end
end
