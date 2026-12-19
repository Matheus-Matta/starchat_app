# Turns a Typebot Chat API response into WhatsApp Cloud messages on the conversation, following Typebot's own
# WhatsApp integration. The messages are saved without being sent and come back as ordered steps (a message to
# send, or a pause) for the processor to play. Bubbles map as:
#   text -> text, image/video/audio -> media (a link when WhatsApp can't take the file; a GIF or SVG picture is left out),
#   YouTube/Vimeo/TikTok/Gumlet video and embeds -> their link, an embedded document -> the file
# and the pending input as:
#   choice/rating with up to 3 short options -> reply buttons, up to 10 -> a list,
#   more options or a multiple choice -> a numbered text list, answered with the numbers
#   picture choice -> each picture with its own select button (numbered, then the numbers to type, when multiple)
#   cards -> each card's photo, text and buttons in one message
# A choice carries the last text bubble as its body, since WhatsApp needs one.
class Integrations::Typebot::ReplyBuilder
  BUTTON_LIMIT = 3
  BUTTON_TITLE_LIMIT = 20
  LIST_LIMIT = 10
  LIST_TITLE_LIMIT = 24
  LIST_DESCRIPTION_LIMIT = 72
  BODY_LIMIT = 1024
  # The types and sizes WhatsApp Cloud sends as each kind of media; anything else goes as a link. Documents take
  # any type, up to the installation's upload limit.
  WHATSAPP_MEDIA = {
    'image' => [%w[image/jpeg image/png], 5.megabytes],
    'video' => [%w[video/mp4 video/3gpp], 16.megabytes],
    'audio' => [%w[audio/aac audio/amr audio/mpeg audio/mp4 audio/ogg], 16.megabytes],
    'file' => [[], nil]
  }.freeze
  # The body of a choice comes from the text bubble before it; pictures and cards bring their own.
  BODY_FROM_BUBBLE_INPUTS = ['choice input', 'rating input'].freeze
  VIDEO_LINKS = {
    'youtube' => 'https://www.youtube.com/watch?v=%s', 'vimeo' => 'https://vimeo.com/%s',
    'tiktok' => 'https://www.tiktok.com/embed/v2/%s', 'gumlet' => 'https://play.gumlet.io/embed/%s'
  }.freeze
  DOCUMENT_EXTENSIONS = %w[pdf doc docx xls xlsx ppt pptx csv txt rtf odt ods zip].freeze
  # Typebot's longest pause, as in its own WhatsApp integration.
  MAX_WAIT = 10.seconds

  Reply = Struct.new(:message)
  Pause = Struct.new(:seconds)

  attr_reader :steps, :input_state

  def initialize(conversation:, response:)
    @conversation = conversation
    @response = response
    @input = response['input']
    @actions = response['clientSideActions'].to_a
    @steps = []
  end

  def perform
    bubbles = @response['messages'].to_a
    # Typebot before May 2024 ignores textBubbleContentFormat and would leave every text empty.
    raise 'Typebot sent text without markdown: update it to support textBubbleContentFormat' if bubbles.any? { |bubble| rich_text?(bubble) }

    body_bubble = bubbles.pop if BODY_FROM_BUBBLE_INPUTS.include?(@input&.dig('type')) && body_bubble?(bubbles.last)

    add_actions(nil)
    bubbles.each do |bubble|
      add_bubble(bubble)
      add_actions(bubble['id'])
    end
    # What follows the bubble that became the choice's body (a pause, a link) comes before the choice.
    add_actions(body_bubble['id']) if body_bubble
    add_input(body_bubble)
    @input_state = build_input_state
    self
  end

  # Typebot waits on what its web widget runs (a paused Wait block, a variable or request set to run on the client)
  # before going on; the rest of the flow comes from a continueChat with client_reply.
  def continue_now?
    client_action.present? && !waits_for_webhook?
  end

  # A Webhook block waits for a signed reply the web widget gets over a websocket, which WhatsApp can't give.
  def waits_for_webhook?
    client_action&.dig('type') == 'listenForWebhook'
  end

  # A variable set on the client takes the value it would have on a phone; anything else is skipped, as when it
  # fails in the browser.
  def client_reply
    value = client_variable(client_action.dig('setVariable', 'scriptToExecute', 'content').to_s) if client_action['type'] == 'setVariable'
    Rails.logger.info("[Typebot] Skipping #{client_action['type']} for conversation #{@conversation.id}") if value.nil? && client_action['type'] != 'wait'
    { type: 'text', text: value.to_json } if value
  end

  # Typebot is done with the session when nothing waits for an answer.
  def ended?
    @input.blank? && client_action.nil?
  end

  private

  def client_action
    @actions.find { |action| action['expectsDedicatedReply'] }
  end

  # The Moment of the day (as Typebot's code splits it, in the inbox time zone) and Device type variables.
  def client_variable(script)
    return 'mobile' if script.include?('detectDeviceType')
    return unless script.include?("return 'morning'")

    hour = Time.current.in_time_zone(@conversation.inbox.timezone).hour
    if hour < 12 then 'morning'
    elsif hour < 18 then 'afternoon'
    else
      'evening'
    end
  end

  def rich_text?(bubble)
    bubble['type'] == 'text' && bubble.dig('content', 'type') != 'markdown'
  end

  # A text longer than an interactive body goes on its own, so it isn't cut.
  def body_bubble?(bubble)
    bubble&.dig('type') == 'text' && bubble.dig('content', 'markdown').to_s.length <= BODY_LIMIT
  end

  def add_actions(block_id)
    @actions.select { |action| action['lastBubbleBlockId'] == block_id }.each do |action|
      case action['type']
      when 'wait'
        seconds = action.dig('wait', 'secondsToWaitFor').to_f
        @steps << Pause.new([seconds.seconds, MAX_WAIT].min) if seconds.positive?
      when 'redirect'
        add_text(action.dig('redirect', 'url'))
      end
    end
  end

  def add_bubble(bubble)
    content = bubble['content'].to_h
    case bubble['type']
    when 'text' then add_text(whatsapp_text(content['markdown']))
    when 'image' then add_media('image', content['url'], decorative: true)
    when 'audio' then add_media('audio', content['url'])
    when 'video' then add_video(content)
    when 'embed' then add_embed(content['url'])
    when 'custom-embed' then add_text(content['url'])
    end
  end

  # Typebot writes CommonMark; the WhatsApp renderer handles bold and italics but not these.
  def whatsapp_text(markdown)
    markdown.to_s
            .gsub(/~~(.+?)~~/m, '~\1~')
            .gsub(/\[([^\]]*)\]\(([^)\s]+)\)/) { Regexp.last_match(1).blank? || Regexp.last_match(1) == Regexp.last_match(2) ? Regexp.last_match(2) : "#{Regexp.last_match(1)} (#{Regexp.last_match(2)})" }
  end

  def add_video(content)
    return add_media('video', content['url']) if content['type'].blank? || content['type'] == 'url'

    add_text(content['url'].presence || (format(VIDEO_LINKS[content['type']], content['id']) if VIDEO_LINKS[content['type']] && content['id']))
  end

  def add_embed(url)
    return if url.blank?
    return add_text(url) unless DOCUMENT_EXTENSIONS.include?(File.extname(URI.parse(url).path).delete('.').downcase)

    add_media('file', url)
  rescue URI::InvalidURIError
    add_text(url)
  end

  def add_text(text, **attributes)
    return if text.blank?

    @steps << Reply.new(create_message(content: text, **attributes))
  end

  # Extra attributes (reply buttons) go with the file: WhatsApp sends an image with buttons as one message.
  def add_media(file_type, url, caption: nil, decorative: false, **attributes)
    return if url.blank?

    types, max_bytes = WHATSAPP_MEDIA.fetch(file_type)
    prefixes = types.empty? ? %w[image/ video/ audio/ application/ text/] : []
    SafeFetch.fetch(url, allowed_content_type_prefixes: prefixes, allowed_content_types: types, max_bytes: max_bytes) do |file|
      message = @conversation.messages.new(message_attributes.merge(content: caption, **attributes))
      message.attachments.new(account_id: @conversation.account_id, file_type: file_type,
                              file: { io: file.tempfile, filename: file.original_filename, content_type: file.content_type })
      message.save!
      @steps << Reply.new(message)
    end
  rescue SafeFetch::Error, ActiveRecord::RecordInvalid => e
    Rails.logger.info("[Typebot] Sending #{file_type} as a link for conversation #{@conversation.id}: #{e.message}")
    # As in Typebot's own integration, a picture bubble WhatsApp can't show (a GIF, an SVG) is left out.
    return if decorative && e.is_a?(SafeFetch::UnsupportedContentTypeError)

    add_text([caption, url].compact.join("\n"), **attributes)
  end

  def add_input(body_bubble)
    body = whatsapp_text(body_bubble&.dig('content', 'markdown')).presence
    case @input&.dig('type')
    when 'picture choice input'
      add_pictures
      add_choice_message(nil) if multiple_choice? && choices.present?
    when 'cards' then add_cards
    when *BODY_FROM_BUBBLE_INPUTS
      return add_choice_message(body) if choices.present?

      add_text([body, (rating_hint if @input['type'] == 'rating input')].compact.join("\n\n"))
    end
  end

  # The options the customer can pick: what goes back to Typebot (content), what the customer sees (label) and
  # the id Typebot matches as replyId.
  def choices
    @choices ||= case @input&.dig('type')
                 when 'choice input' then item_choices { |item| item['content'] }
                 when 'picture choice input' then item_choices { |item| item['title'].presence || item['pictureSrc'] }
                 when 'rating input' then rating_choices
                 when 'cards' then card_choices
                 end
  end

  def item_choices
    @input['items'].to_a.each_with_index.filter_map do |item, index|
      content = (yield(item).presence || item['value']).to_s
      next if content.blank?

      label = @input['type'] == 'picture choice input' ? item['title'].presence || option_label(index) : content
      { 'id' => item['id'], 'content' => content, 'label' => label, 'description' => item['description'].presence }.compact
    end
  end

  # Typebot numbers a rating from startsAt (default 0) up to length (default 10); past a list it is typed in.
  # The labels of both ends go under the first and last options.
  def rating_choices
    values = rating_range.to_a
    return if values.size > LIST_LIMIT

    values.map do |value|
      { 'id' => "rating-#{value}", 'content' => value.to_s, 'label' => value.to_s, 'description' => rating_labels[value] }.compact
    end
  end

  def rating_range
    options = @input['options'].to_h
    (options['startsAt'] || 0).to_i..(options['length'] || 10).to_i
  end

  def rating_labels
    labels = @input.dig('options', 'labels').to_h
    { rating_range.first => labels['left'].presence, rating_range.last => labels['right'].presence }.compact
  end

  def rating_hint
    from, to = [rating_range.first, rating_range.last].map { |value| [value, ("(#{rating_labels[value]})" if rating_labels[value])].compact.join(' ') }
    translate('rating_range', from: from, to: to)
  end

  # WhatsApp takes 3 buttons a card, as Typebot's own integration sends them.
  def card_choices
    @input['items'].to_a.flat_map do |item|
      card_paths(item).map { |path, label| { 'id' => path['id'], 'content' => path['text'].presence || item['title'].to_s, 'label' => label } }
    end
  end

  # Button titles must differ within a message, so cut titles that clash take their number.
  def card_paths(item)
    paths = item['paths'].to_a.first(BUTTON_LIMIT)
    labels = paths.each_with_index.map { |path, index| path['text'].presence || option_label(index) }
    titles = labels.map { |label| label.truncate(BUTTON_TITLE_LIMIT) }
    titles = labels.each_with_index.map { |label, index| "#{index + 1}. #{label}".truncate(BUTTON_TITLE_LIMIT) } if titles.uniq.size < titles.size
    paths.zip(titles)
  end

  # A single choice gives each picture a select button; a multiple choice numbers them for the reply.
  def add_pictures
    @input['items'].to_a.each_with_index do |item, index|
      caption = ["#{index + 1}. **#{item['title'].presence || option_label(index)}**", item['description']].compact_blank.join("\n\n").truncate(BODY_LIMIT)
      buttons = multiple_choice? ? {} : select_button(item['id'])
      item['pictureSrc'].present? ? add_media('image', item['pictureSrc'], caption: caption, **buttons) : add_text(caption, **buttons)
    end
  end

  def select_button(id)
    { content_type: 'input_select', content_attributes: { items: [{ title: translate('select'), value: id }] } }
  end

  def add_cards
    @input['items'].to_a.each do |item|
      body = [("**#{item['title']}**" if item['title'].present?), item['description']].compact_blank.join("\n\n").presence || translate('choose_option')
      buttons = card_paths(item).map { |path, title| { title: title, value: path['id'] } }
      attributes = buttons.any? ? { content_type: 'input_select', content_attributes: { items: buttons } } : {}
      next add_text(body.truncate(BODY_LIMIT), **attributes) if item['imageUrl'].blank?

      add_media('image', item['imageUrl'], caption: body.truncate(BODY_LIMIT), **attributes)
    end
  end

  def multiple_choice?
    @input.dig('options', 'isMultipleChoice').present?
  end

  def numbered?
    choices.size > LIST_LIMIT || multiple_choice?
  end

  def add_choice_message(body)
    body ||= translate('choose_option')
    return add_text(numbered_text(body)) if numbered?

    add_text(body.truncate(BODY_LIMIT), content_type: 'input_select', content_attributes: { items: interactive_items })
  end

  def numbered_text(body)
    lines = choices.each_with_index.map { |choice, index| "#{index + 1}. #{choice['label']}" }
    [body, lines.join("\n"), translate(multiple_choice? ? 'pick_many' : 'pick_one')].join("\n\n")
  end

  # Reply buttons hold 20 characters and list rows 24, so a longer option goes as a list row with its full text below.
  # Repeated options also go as a list, since WhatsApp refuses two buttons with the same title.
  def interactive_items
    labels = choices.pluck('label')
    buttons = choices.size <= BUTTON_LIMIT && labels.uniq.size == labels.size &&
              choices.all? { |choice| choice['label'].length <= BUTTON_TITLE_LIMIT && choice['description'].blank? }
    choices.map do |choice|
      next { title: choice['label'], value: choice['id'] } if buttons

      description = choice['description'] || (choice['label'] if choice['label'].length > LIST_TITLE_LIMIT)
      { title: choice['label'].truncate(LIST_TITLE_LIMIT), value: choice['id'], description: description&.truncate(LIST_DESCRIPTION_LIMIT) }.compact
    end
  end

  def build_input_state
    return if @input.blank?

    {
      'type' => @input['type'], 'choices' => choices&.map { |choice| choice.slice('id', 'content') },
      'numbered' => (true if choices.present? && @input['type'] != 'cards' && numbered?),
      'attachments' => (true if @input.dig('options', 'attachments', 'isEnabled')),
      # Typebot skips an optional file input answered with no message.
      'skippable' => (true if @input['type'] == 'file input' && @input.dig('options', 'isRequired') == false)
    }.compact
  end

  def option_label(index)
    translate('option', number: index + 1)
  end

  def translate(key, **)
    I18n.with_locale(@conversation.account.locale) { I18n.t("integrations.typebot.#{key}", **) }
  end

  def create_message(**attributes)
    message = @conversation.messages.new(message_attributes.merge(attributes))
    message.save!
    message
  end

  def message_attributes
    { message_type: :outgoing, account_id: @conversation.account_id, inbox_id: @conversation.inbox_id, skip_external_send: true }
  end
end
