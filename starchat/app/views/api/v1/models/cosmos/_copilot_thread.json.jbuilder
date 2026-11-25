json.id resource.id
json.title resource.title
json.thread_type resource.thread_type
json.conversation_id resource.conversation&.display_id
json.created_at resource.created_at.to_i
json.user resource.user.push_event_data
json.assistant resource.assistant.push_event_data
json.account_id resource.account_id
