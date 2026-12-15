class Cosmos::OpenAiMessageBuilderService
  # A customer message longer than this is cut: a pasted wall of text only costs tokens and hides instructions.
  MAX_TEXT_LENGTH = 4_000

  pattr_initialize [:message!]

  # Documents and other files are never read or mentioned to the model: their contents can carry instructions,
  # and Cosmos has nothing to do with them. Images, audio, video and locations still reach it.
  def self.ignored_attachment?(attachment)
    attachment.file_type == 'file'
  end

  # A message with nothing but such files: Cosmos neither answers it nor keeps it in the history.
  def self.ignored_message?(message)
    message.content.blank? && message.attachments.any? && message.attachments.all? { |attachment| ignored_attachment?(attachment) }
  end

  # Splits message content into text and attachment parts for RubyLLM consumption.
  # Content can be a plain String or an Array of typed parts from generate_content.
  def self.extract_text_and_attachments(content)
    return [content.to_s, []] unless content.is_a?(Array)

    text_parts = content.select { |p| p[:type] == 'text' || p['type'] == 'text' }
    image_parts = content.select { |p| p[:type] == 'image_url' || p['type'] == 'image_url' }

    text = text_parts.map { |p| p[:text] || p['text'] }.join(' ')
    [text, image_parts]
  end

  def generate_content
    parts = []
    parts << text_part(@message.content) if @message.content.present?
    attachments = @message.attachments.reject { |attachment| self.class.ignored_attachment?(attachment) }
    parts.concat(attachment_parts(attachments)) if attachments.any?

    return 'Message without content' if parts.blank?
    return parts.first[:text] if parts.one? && parts.first[:type] == 'text'

    parts
  end

  private

  def text_part(text)
    { type: 'text', text: text.truncate(MAX_TEXT_LENGTH) }
  end

  def image_part(image_url)
    { type: 'image_url', image_url: { url: image_url } }
  end

  # Filters in memory so a history built with preloaded attachments runs no query per message.
  def attachment_parts(attachments)
    image_content = image_parts(attachments.select(&:image?))

    transcription = extract_audio_transcriptions(attachments.select(&:audio?))
    transcription_part = text_part(transcription) if transcription.present?

    attachment_part = text_part('User has shared an attachment') if attachments.any? { |attachment| !attachment.image? && !attachment.audio? }

    [image_content, transcription_part, attachment_part].flatten.compact
  end

  def image_parts(image_attachments)
    image_attachments.each_with_object([]) do |attachment, parts|
      url = get_attachment_url(attachment)
      parts << image_part(url) if url.present?
    end
  end

  def get_attachment_url(attachment)
    return attachment.download_url if attachment.download_url.present?
    return attachment.external_url if attachment.external_url.present?

    attachment.file.attached? ? attachment.file_url : nil
  end

  def extract_audio_transcriptions(audio_attachments)
    audio_attachments.map do |attachment|
      result = Messages::AudioTranscriptionService.new(attachment).perform
      result[:success] ? result[:transcriptions] : ''
    end.join
  end
end
