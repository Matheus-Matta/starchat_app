require 'rails_helper'

RSpec.describe Starchat::Concerns::Attachment do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }

  describe '#enqueue_audio_transcription' do
    context 'when the audio attachment is on an incoming message' do
      let(:message) { create(:message, account: account, conversation: conversation, message_type: :incoming) }

      it 'enqueues Messages::AudioTranscriptionJob' do
        expect do
          message.attachments.create!(account: account, file_type: :audio)
        end.to have_enqueued_job(Messages::AudioTranscriptionJob)
      end
    end

    context 'when the audio attachment is on an outgoing message' do
      let(:message) { create(:message, account: account, conversation: conversation, message_type: :outgoing) }

      it 'does not enqueue Messages::AudioTranscriptionJob (only the manual context-menu action does)' do
        expect do
          message.attachments.create!(account: account, file_type: :audio)
        end.not_to have_enqueued_job(Messages::AudioTranscriptionJob)
      end
    end

    context 'when the attachment is not audio' do
      let(:message) { create(:message, account: account, conversation: conversation, message_type: :incoming) }

      it 'does not enqueue Messages::AudioTranscriptionJob' do
        expect do
          message.attachments.create!(account: account, file_type: :image)
        end.not_to have_enqueued_job(Messages::AudioTranscriptionJob)
      end
    end

    it 'enqueues one transcription when the incoming message also updates the conversation' do
      # A blank waiting_since makes the incoming message update the conversation, which autosaves
      # the message and commits the attachment a second time.
      conversation.update!(waiting_since: nil)
      message = conversation.messages.build(account: conversation.account, inbox: conversation.inbox,
                                            sender: conversation.contact, message_type: :incoming, content: nil)
      message.attachments.new(
        account_id: conversation.account_id,
        file_type: :audio,
        file: { io: Rails.root.join('spec/assets/sample.ogg').open, filename: 'voice.ogg', content_type: 'audio/ogg' }
      )

      expect { message.save! }.to have_enqueued_job(Messages::AudioTranscriptionJob).once
    end
  end
end
