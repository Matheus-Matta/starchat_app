class RoomChannel < ApplicationCable::Channel
  def self.account_user_stream(account_id, user_id)
    "account_#{account_id}_user_#{user_id}"
  end

  def subscribed
    # TODO: should we only do ensure stream  if current account is present?
    # for now going ahead with guard clauses in update_subscription and broadcast_presence
    current_user
    current_account
    ensure_stream
    update_subscription

    if @current_user.is_a?(User)
      # Sync Redis status with DB status on connection to ensure consistency.
      # This respects manual 'offline'/'busy' status if set in DB.
      account_user = @current_user.account_users.find_by(account_id: @current_account.id)
      if account_user&.availability.present?
        db_status = account_user.availability
        ::OnlineStatusTracker.set_status(@current_account.id, @current_user.id, db_status)
      end
    end

    broadcast_presence
  end

  def update_presence
    # Check if user was already online before updating timestamp
    was_online = ::OnlineStatusTracker.get_presence(@current_account.id, @current_user.class.name, @current_user.id)

    update_subscription
    private_broadcast_presence

    # If user was not online (expired), broadcast their return to the account
    PresenceBroadcastJob.perform_later(@current_account.id) unless was_online
  end

  def unsubscribed
    # We are not clearing presence immediately to avoid flickering on reconnect
    # The presence will naturally expire after PRESENCE_DURATION (60s)
    return if @current_account.blank?

    PresenceBroadcastJob.set(wait: ::OnlineStatusTracker::PRESENCE_DURATION).perform_later(@current_account.id)

    # Log no audit se o usuário (não Contact) ainda estiver offline após PRESENCE_DURATION
    # (ou seja, não reconectou dentro da janela)
    return unless @current_user.is_a?(User)

    Starchat::LogUserOfflineJob
      .set(wait: ::OnlineStatusTracker::PRESENCE_DURATION + 5.seconds)
      .perform_later(@current_user.id, @current_account.id, 'connection_lost')
  end

  private

  def broadcast_presence
    return if @current_account.blank?

    # Full broadcast to everyone in the account
    PresenceBroadcastJob.perform_later(@current_account.id)
    # Also send immediately to the subscriber
    private_broadcast_presence
  end

  def private_broadcast_presence
    return if @current_account.blank?

    data = { account_id: @current_account.id, users: ::OnlineStatusTracker.get_available_users(@current_account.id) }
    if @current_user.is_a? User
      data[:contacts] = ::OnlineStatusTracker.get_available_contacts(@current_account.id)
      data[:work_preferences] = work_preferences
    end

    ActionCable.server.broadcast(pubsub_token, { event: 'presence.update', data: data })
  end

  def work_preferences
    @current_user.account_users.find_by!(account_id: @current_account.id).slice(:accepts_conversations, :accepts_calls)
  end

  def ensure_stream
    stream_from pubsub_token
    return unless @current_account.present? && @current_user.is_a?(User)

    stream_from "account_#{@current_account.id}"
    stream_from(self.class.account_user_stream(@current_account.id, @current_user.id)) { connection.close(reason: 'unauthorized') }
  end

  def update_subscription
    return if @current_account.blank?

    ::OnlineStatusTracker.update_presence(@current_account.id, @current_user.class.name, @current_user.id)
  end

  def pubsub_token
    @pubsub_token ||= params[:pubsub_token]
  end

  def current_user
    @current_user ||= if params[:user_id].blank?
                        ContactInbox.find_by!(pubsub_token: pubsub_token).contact
                      else
                        User.find_by!(pubsub_token: pubsub_token, id: params[:user_id])
                      end
  end

  def current_account
    return if current_user.blank?

    @current_account ||= if @current_user.is_a? Contact
                           @current_user.account
                         else
                           @current_user.accounts.find(params[:account_id])
                         end
  end
end
