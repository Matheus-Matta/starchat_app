# Runs a published Typebot on a WhatsApp Cloud inbox, the way Typebot's own WhatsApp integration does. The first
# customer message starts a session with the conversation data as prefilled variables; each following one
# continues it. The session and the pending input live in the conversation's additional_attributes['typebot']
# until the flow ends, which hands the conversation off to the agents or resolves it, as the hook settings say.
class Integrations::Typebot::ProcessorService < Integrations::BotProcessorService
  STATE_KEY = 'typebot'.freeze
  # WhatsApp still delivers a media message for a moment after taking it, so the message after it waits.
  MEDIA_GAP = 1.second
  # Client-side actions (paused Wait blocks, mostly) followed in one go; a flow looping on them stops here until
  # the customer writes.
  MAX_CONTINUES = 10
  # A customer back after this starts the flow over, as with the default of Typebot's own WhatsApp integration.
  SESSION_EXPIRY = 4.hours
  # WhatsApp sends each photo or document of an album as its own message, a moment apart.
  ALBUM_GAP = 3.seconds

  # A step can take minutes, while calls, Cosmos and agents write other additional attributes, so the
  # conversation is reloaded under a lock and only the Typebot key changes. A nil state removes it.
  def self.write_state(conversation, state)
    conversation.transaction do
      attributes = conversation.reload(lock: true).additional_attributes.to_h
      conversation.update!(additional_attributes: state ? attributes.merge(STATE_KEY => state) : attributes.except(STATE_KEY))
    end
  end

  # The photos, videos and documents sent together answer as one message, as in Typebot's own integration: the
  # message waits a moment and leaves the answer to a newer one. Conversations with an agent don't wait.
  def self.album_continues?(message)
    return false unless message.conversation.pending? && media?(message)

    sleep(ALBUM_GAP)
    message.conversation.messages.incoming.where(id: (message.id + 1)..).any? { |newer| media?(newer) }
  end

  def self.media?(message)
    message.attachments.any? { |attachment| attachment.image? || attachment.video? || attachment.file? }
  end

  private

  def process_content(message)
    session_id, response = typebot_response(message)
    return if response.blank?

    builder = play(session_id, response)
    MAX_CONTINUES.times do
      break unless builder.continue_now?

      builder = play(session_id, client.continue_chat(session_id, builder.client_reply))
    end
    return end_flow if builder.ended?
    return hand_off_unanswerable if builder.waits_for_webhook?

    mark_replied
  end

  # Saves where the flow is before sending, so a failed send doesn't lose the session.
  def play(session_id, response)
    builder = Integrations::Typebot::ReplyBuilder.new(conversation: conversation, response: response).perform
    save_state(session_id, builder.input_state.to_h)
    send_steps(builder.steps)
    builder
  end

  def typebot_response(message)
    state = conversation.additional_attributes.to_h[STATE_KEY]
    return start_chat if state.blank? || Time.zone.at(state['saved_at'].to_i) < SESSION_EXPIRY.ago
    # A job Sidekiq puts back when it stops runs again: its message must not answer the next input.
    return if state['message_id'] == message.id
    # As in Typebot's own integration, what the customer sent while the bot was answering is dropped, so it
    # doesn't answer the question that came after it.
    return if message.created_at <= replied_at(state)

    messages = answered_messages(message, state)
    input = state['input'].to_h
    # Typebot skips an optional file input answered with no message, so anything but a file skips it.
    return [state['session_id'], client.continue_chat(state['session_id'], nil)] if input['skippable'] && files(messages).none?

    # Messages WhatsApp couldn't deliver and ones with nothing to answer leave the flow where it is.
    answer = reply(messages, input)
    [state['session_id'], client.continue_chat(state['session_id'], answer)] if answer
  rescue Integrations::Typebot::Client::SessionNotFound
    start_chat
  end

  def replied_at(state)
    Time.zone.at(state['replied_at'].to_f)
  end

  # An album answers with all its photos and documents since the bot last replied.
  def answered_messages(message, state)
    return [message] unless self.class.media?(message)

    conversation.messages.incoming.where(id: (state['message_id'].to_i + 1)..message.id, created_at: replied_at(state)..)
                .order(:id).to_a.reverse.take_while { |sent| self.class.media?(sent) }.reverse
  end

  def start_chat
    response = client.start_chat(prefilled_variables, reply([event_data[:message]], {}))
    [response['sessionId'], response]
  end

  def prefilled_variables
    contact = conversation.contact
    {
      account_id: conversation.account_id, inbox_id: conversation.inbox_id, inbox_name: conversation.inbox.name,
      conversation_id: conversation.display_id, contact_id: contact.id, contact_name: contact.name,
      contact_email: contact.email, phone_number: contact.phone_number, message: event_data[:message].content
    }.compact_blank.transform_values(&:to_s)
  end

  # As Typebot's WhatsApp integration sends it: the option text with the tapped option id as replyId, a voice
  # note as audio, files as links (attached to a text input that takes them), a location as its coordinates and a
  # shared contact as its phone number.
  # An answer Typebot doesn't accept for the input comes back with its retry message.
  def reply(messages, input)
    message = messages.last
    return if message.content_attributes['is_unsupported']

    urls = files(messages).map(&:download_url)
    return { type: 'text', text: urls.join(', ') } if input['type'] == 'file input' && urls.any?

    audio = files(messages).find(&:audio?)
    return { type: 'audio', url: audio.download_url } if audio && message.content.blank?

    choice = chosen(message, input)
    attached = urls.presence if input['attachments']
    content = messages.map(&:content).compact_blank.join("\n\n").presence
    text = choice&.dig('content') || content || attachment_text(message) || (urls.join(', ') unless attached)
    return if text.blank? && attached.blank?

    { type: 'text', text: text.to_s, metadata: ({ replyId: choice['id'] } if choice&.dig('id')), attachedFileUrls: attached }.compact
  end

  def files(messages)
    messages.flat_map(&:attachments).select { |attachment| attachment.file.attached? }
  end

  # A tapped button or list row carries its option id, and a typed option counts in any case. A typed number
  # picks the option at that place; a multiple choice takes several and goes back as their texts.
  def chosen(message, input)
    choices = input['choices'].to_a
    reply_id = message.content_attributes['interactive_reply_id']
    return choices.find { |choice| choice['id'] == reply_id } if reply_id.present?

    text = message.content.to_s.strip
    typed = choices.find { |choice| choice['content'].to_s.casecmp?(text) }
    return typed if typed
    return if choices.empty? || !text.match?(/\A\d+([\s,;]+\d+)*\z/)

    picked = text.scan(/\d+/).filter_map { |number| choices[number.to_i - 1] if number.to_i.positive? }.uniq
    return picked.first if picked.one?

    { 'content' => picked.pluck('content').join(', ') } if picked.any? && input['numbered']
  end

  def attachment_text(message)
    location = message.attachments.find(&:location?)
    return "#{location.coordinates_lat}, #{location.coordinates_long}" if location

    # A contact WhatsApp shares with no number carries a placeholder text instead.
    phone = message.attachments.find(&:contact?)&.fallback_title
    phone if phone.to_s.match?(/\d/)
  end

  def send_steps(steps)
    steps.each_with_index do |step, index|
      next sleep(step.seconds) if step.is_a?(Integrations::Typebot::ReplyBuilder::Pause)

      sleep(MEDIA_GAP) if index.positive? && steps[index - 1].try(:message)&.attachments&.any?
      SendReplyJob.perform_now(step.message.id)
    end
  end

  def save_state(session_id, input)
    self.class.write_state(conversation, { 'session_id' => session_id, 'input' => input, 'message_id' => event_data[:message].id, 'saved_at' => Time.current.to_i })
  end

  # Marks when the bot finished answering, for the messages sent before it to be dropped.
  def mark_replied
    state = conversation.additional_attributes.to_h[STATE_KEY]
    self.class.write_state(conversation, state.merge('replied_at' => Time.current.to_f)) if state
  end

  # No WhatsApp message can answer a Webhook block, so an agent takes over and the error points to the flow to change.
  def hand_off_unanswerable
    StarchatsExceptionTracker.new(StandardError.new("Typebot #{hook.settings['public_id']} waits for a webhook, which WhatsApp can't answer"),
                                  account: hook.account).capture_exception
    self.class.write_state(conversation, nil)
    conversation.bot_handoff!
  end

  def end_flow
    self.class.write_state(conversation, nil)
    hook.settings['end_action'] == 'resolve' ? conversation.resolved! : conversation.bot_handoff!
  end

  def client
    @client ||= Integrations::Typebot::Client.new(hook.settings)
  end
end
