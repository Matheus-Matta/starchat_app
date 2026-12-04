module Starchat::DeviseOverrides::SessionsController
  include SamlAuthenticationHelper
  include Starchat::DeviseOverrides::DeviceVerificationConcern

  QUEUE_LOG_LIMIT = 50
  LOGOUT_CONVERSATION_LIMIT = 200
  LOGOUT_CONVERSATION_STATUSES = %w[open pending snoozed].freeze

  def create
    # Normalize the same way find_user_for_authentication does, so a padded or
    # mixed-case email cannot miss the SAML guard yet still match on sign-in.
    normalized_email = params[:email].to_s.strip.downcase.presence
    if saml_user_attempting_password_auth?(normalized_email, sso_auth_token: params[:sso_auth_token])
      render json: {
        success: false,
        message: I18n.t('messages.login_saml_user'),
        errors: [I18n.t('messages.login_saml_user')]
      }, status: :unauthorized
      return
    end

    super
  end

  def render_create_success
    create_audit_event('sign_in') unless @impersonation
    super
  end

  def destroy
    create_audit_event('sign_out') unless impersonation_session?
    log_assigned_conversations_on_logout
    super
  end

  def impersonation_session?
    token_entry = @resource&.tokens&.dig(@token&.client) || {}
    token_entry['impersonation'] || token_entry[:impersonation]
  end

  def create_audit_event(action)
    return unless @resource

    # Para sign_out, registra como o usuário saiu (manual, browser_closed, etc.)
    # O frontend envia via query param: ?logout_reason=manual ou browser_closed
    extra_changes = {}
    if action == 'sign_out'
      reason = params[:logout_reason].presence || 'manual'
      extra_changes = {
        logout_reason: reason,
        user_agent: request.user_agent,
        ip_address: request.remote_ip
      }
    end

    associated_type = 'Account'
    @resource.accounts.each do |account|
      @resource.audits.create(
        action: action,
        user_id: @resource.id,
        associated_id: account.id,
        associated_type: associated_type,
        audited_changes: extra_changes,
        remote_address: request.remote_ip
      )
    end
  end

  def log_assigned_conversations_on_logout
    return unless @resource

    @resource.accounts.find_each do |account|
      conversations = account.conversations
                             .where(assignee_id: @resource.id, status: LOGOUT_CONVERSATION_STATUSES)
                             .limit(LOGOUT_CONVERSATION_LIMIT)
      next if conversations.blank?

      queue_cache = {}

      conversations.find_each do |conversation|
        queue_cache[conversation.inbox_id] ||= ::AutoAssignment::InboxRoundRobinService
                                               .new(inbox: conversation.inbox)
                                               .queue_snapshot(limit: QUEUE_LOG_LIMIT)

        Starchat::AuditLog.create(
          auditable: conversation,
          action: 'assignee_sign_out',
          user: @resource,
          associated: account,
          audited_changes: {
            assignee_id: conversation.assignee_id,
            inbox_id: conversation.inbox_id,
            conversation_display_id: conversation.display_id,
            conversation_status: conversation.status,
            assignment_source: 'sign_out',
            queue_snapshot: queue_cache[conversation.inbox_id],
            queue_size: queue_cache[conversation.inbox_id]&.size
          }.compact
        )
      end
    end
  rescue StandardError => e
    Rails.logger.error("Logout audit log failed for user #{@resource&.id}: #{e.class} #{e.message}")
  end
end
