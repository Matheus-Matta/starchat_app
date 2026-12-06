# == Schema Information
#
# Table name: notifications
#
#  id                   :bigint           not null, primary key
#  last_activity_at     :datetime
#  meta                 :jsonb
#  notification_type    :integer          not null
#  primary_actor_type   :string           not null
#  read_at              :datetime
#  secondary_actor_type :string
#  snoozed_until        :datetime
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
#  primary_actor_id     :bigint           not null
#  secondary_actor_id   :bigint
#  user_id              :bigint           not null
#
# Indexes
#
#  idx_notifications_performance                   (user_id,account_id,snoozed_until,read_at)
#  index_notifications_on_account_id               (account_id)
#  index_notifications_on_last_activity_at         (last_activity_at)
#  index_notifications_on_user_id                  (user_id)
#  uniq_primary_actor_per_account_notifications    (primary_actor_type,primary_actor_id)
#  uniq_secondary_actor_per_account_notifications  (secondary_actor_type,secondary_actor_id)
#

class Notification < ApplicationRecord
  include MessageFormatHelper
  belongs_to :account
  belongs_to :user

  belongs_to :primary_actor, polymorphic: true
  belongs_to :secondary_actor, polymorphic: true, optional: true

  NOTIFICATION_TYPES = {
    conversation_creation: 1,
    conversation_assignment: 2,
    assigned_conversation_new_message: 3,
    conversation_mention: 4,
    participating_conversation_new_message: 5,
    sla_missed_first_response: 6,
    sla_missed_next_response: 7,
    sla_missed_resolution: 8,
    inbox_connection_update: 9,
    incoming_call: 10,
    cosmos_supervision_alert: 11,
    voice_call_missed: 12
  }.freeze

  enum :notification_type, NOTIFICATION_TYPES

  before_create :set_last_activity_at
  after_create_commit :process_notification_delivery, :dispatch_create_event
  after_destroy_commit :dispatch_destroy_event
  after_update_commit :dispatch_update_event

  PRIMARY_ACTORS = %w[Conversation Inbox].freeze

  def push_event_data
    # Secondary actor could be nil for cases like system assigning conversation
    payload = {
      id: id,
      notification_type: notification_type,
      primary_actor_type: primary_actor_type,
      primary_actor_id: primary_actor_id,
      read_at: read_at,
      secondary_actor: secondary_actor&.push_event_data,
      user: user&.push_event_data,
      created_at: created_at.to_i,
      last_activity_at: last_activity_at.to_i,
      snoozed_until: snoozed_until,
      meta: meta,
      account_id: account_id
    }
    payload.merge!(primary_actor_data) if primary_actor.present?
    payload
  end

  def fcm_push_data
    {
      id: id,
      notification_type: notification_type,
      primary_actor_id: primary_actor_id,
      primary_actor_type: primary_actor_type,
      primary_actor: primary_actor.push_event_data.with_indifferent_access.slice('conversation_id', 'id'),
      account_id: account_id
    }
  end

  NOTIFICATION_TITLE_KEYS = {
    'conversation_creation' => 'notifications.notification_title.conversation_creation',
    'conversation_assignment' => 'notifications.notification_title.conversation_assignment',
    'assigned_conversation_new_message' => 'notifications.notification_title.assigned_conversation_new_message',
    'participating_conversation_new_message' => 'notifications.notification_title.assigned_conversation_new_message',
    'conversation_mention' => 'notifications.notification_title.conversation_mention',
    'sla_missed_first_response' => 'notifications.notification_title.sla_missed_first_response',
    'sla_missed_next_response' => 'notifications.notification_title.sla_missed_next_response',
    'sla_missed_resolution' => 'notifications.notification_title.sla_missed_resolution',
    'inbox_connection_update' => 'notifications.notification_title.inbox_connection_update',
    'incoming_call' => 'notifications.notification_title.incoming_call',
    'cosmos_supervision_alert' => 'notifications.notification_title.cosmos_supervision_alert'
  }.freeze

  def push_message_title
    I18n.with_locale(account.locale || I18n.locale) do
      i18n_key = NOTIFICATION_TITLE_KEYS[notification_type]
      return '' unless i18n_key

      case notification_type
      when 'conversation_creation'
        I18n.t(i18n_key, display_id: conversation.display_id, inbox_name: primary_actor.inbox.name)
      when 'inbox_connection_update'
        I18n.t(i18n_key, inbox_name: primary_actor.name, status: status_from_meta)
      when 'incoming_call'
        I18n.t(i18n_key, inbox_name: primary_actor.name)
      when 'conversation_assignment', 'assigned_conversation_new_message', 'participating_conversation_new_message', 'conversation_mention'
        I18n.t(i18n_key, display_id: conversation&.display_id)
      else
        I18n.t(i18n_key, display_id: primary_actor.try(:display_id))
      end
    end
  end

  def push_message_body
    I18n.with_locale(account.locale || I18n.locale) do
      case notification_type
      when 'conversation_creation', 'sla_missed_first_response'
        message_body(conversation&.messages&.first)
      when 'assigned_conversation_new_message', 'participating_conversation_new_message', 'conversation_mention'
        message_body(secondary_actor)
      when 'conversation_assignment', 'sla_missed_next_response', 'sla_missed_resolution'
        last_msg = conversation&.messages&.then { |m| m.incoming.last || m.outgoing.last }
        message_body(last_msg) if last_msg
      when 'inbox_connection_update'
        I18n.t('notifications.notification_body.inbox_connection_update', inbox_name: primary_actor.name, status: status_from_meta)
      when 'incoming_call'
        I18n.t('notifications.notification_body.incoming_call', from_number: meta&.dig('from_number'))
      when 'cosmos_supervision_alert'
        I18n.t('notifications.notification_body.cosmos_supervision_alert', agent: secondary_actor.try(:name))
      else
        ''
      end
    end
  end

  def status_from_meta
    meta&.dig('status') || 'disconnected'
  end

  def conversation
    primary_actor if primary_actor_type == 'Conversation'
  end

  private

  def message_body(actor)
    sender_name = sender_name(actor)
    content = message_content(actor)
    "#{sender_name}: #{content}"
  end

  def sender_name(actor)
    actor.try(:sender)&.name || ''
  end

  def message_content(actor)
    content = actor.try(:content)
    attachments = actor.try(:attachments)

    if content.present?
      transform_user_mention_content(content.truncate_words(10))
    else
      attachments.present? ? I18n.t('notifications.attachment') : I18n.t('notifications.no_content')
    end
  end

  def process_notification_delivery
    Rails.logger.info("[Notification] Processing delivery for #{notification_type} to user #{user_id}")
    Notification::PushNotificationJob.perform_later(self) if user_subscribed_to_notification?('push')

    # Should we do something about the case where user subscribed to both push and email ?
    # In future, we could probably add condition here to enqueue the job for 30 seconds later
    # when push enabled and then check in email job whether notification has been read already.
    Notification::EmailNotificationJob.perform_later(self) if user_subscribed_to_notification?('email')

    Notification::RemoveDuplicateNotificationJob.perform_later(self)
  end

  def user_subscribed_to_notification?(delivery_type)
    notification_setting = user.notification_settings.find_by(account_id: account.id)
    if notification_setting.blank?
      Rails.logger.warn("[Notification] No notification settings found for user #{user_id} in account #{account_id}")
      return false
    end

    # Check if the user has subscribed to the specified type of notification
    subscribed = notification_setting.public_send("#{delivery_type}_#{notification_type}?")
    Rails.logger.info("[Notification] User #{user_id} subscribed to #{delivery_type}_#{notification_type}: #{subscribed}")
    subscribed
  end

  def dispatch_create_event
    Rails.configuration.dispatcher.dispatch(NOTIFICATION_CREATED, Time.zone.now, notification: self)
  end

  def dispatch_update_event
    Rails.configuration.dispatcher.dispatch(NOTIFICATION_UPDATED, Time.zone.now, notification: self)
  end

  def dispatch_destroy_event
    # Pass serialized data instead of ActiveRecord object to avoid DeserializationError
    # when the async EventDispatcherJob runs after the notification has been deleted
    Rails.configuration.dispatcher.dispatch(
      NOTIFICATION_DELETED,
      Time.zone.now,
      notification_data: {
        id: id,
        user_id: user_id,
        account_id: account_id
      }
    )
  end

  def set_last_activity_at
    self.last_activity_at = created_at
  end

  def primary_actor_data
    {
      primary_actor: primary_actor&.push_event_data,
      # TODO: Rename push_message_title to push_message_body
      push_message_title: push_message_body,
      push_message_body: push_message_body
    }
  end
end

Notification.prepend_mod_with('Notification')
