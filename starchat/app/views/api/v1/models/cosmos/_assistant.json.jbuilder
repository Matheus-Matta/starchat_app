json.account_id resource.account_id
json.avatar_url resource.avatar_url
json.config resource.config.merge(
  'auto_resolve_mode' => resource.auto_resolve_mode,
  'auto_resolve_after' => resource.inactivity_threshold_minutes,
  'send_inactivity_resolution_message' => resource.send_inactivity_resolution_message?,
  'follow_up_enabled' => resource.follow_up_enabled?,
  'follow_up_after' => resource.follow_up_after_minutes,
  'follow_up_limit' => resource.follow_up_limit_count
)
json.created_at resource.created_at.to_i
json.description resource.description
json.guardrails resource.guardrails
json.id resource.id
json.name resource.name
json.response_guidelines resource.response_guidelines
json.supervision_rules resource.supervision_rules
json.updated_at resource.updated_at.to_i
