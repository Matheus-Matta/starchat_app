module Starchat::Conversation
  attr_accessor :cosmos_activity_reason, :cosmos_activity_reason_type

  def can_reply?
    return false if contact_inbox.anonymous_caller?

    super
  end

  def list_of_keys
    super + %w[sla_policy_id]
  end

  def with_cosmos_activity_context(reason:, reason_type:)
    previous_reason = cosmos_activity_reason
    previous_reason_type = cosmos_activity_reason_type

    self.cosmos_activity_reason = reason
    self.cosmos_activity_reason_type = reason_type
    yield
  ensure
    self.cosmos_activity_reason = previous_reason
    self.cosmos_activity_reason_type = previous_reason_type
  end

  # Include select additional_attributes keys (call related) for update events
  def allowed_keys?
    return true if super

    attrs_change = previous_changes['additional_attributes']
    return false unless attrs_change.is_a?(Array) && attrs_change[1].is_a?(Hash)

    changed_attr_keys = attrs_change[1].keys
    changed_attr_keys.intersect?(%w[call_status])
  end

  private

  def determine_conversation_status
    super
    return unless pending?
    return if inbox.external_bot_active?

    assistant = inbox.cosmos_assistant
    return if assistant.blank?

    unless assistant.engages?(contact, self)
      self.status = :open
      return
    end

    self.ai_assignee = assistant if assignee_id.blank?
  end

  def handle_resolved_status_change
    super
    update_applied_sla_completion
  end

  def update_applied_sla_completion
    return unless saved_change_to_status?

    current_applied_sla = applied_sla
    return if current_applied_sla.blank?

    terminal_sla = current_applied_sla.sla_status.in?(%w[hit missed])
    return if terminal_sla && (!resolved? || current_applied_sla.completed_at.present?)

    current_applied_sla.update!(completed_at: resolved? ? Time.current : nil)
  end
end
