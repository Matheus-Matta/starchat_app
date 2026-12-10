# frozen_string_literal: true

module Events::Types
  ### Installation Events ###
  # account events
  ACCOUNT_CREATED = 'account.created'
  ACCOUNT_CACHE_INVALIDATED = 'account.cache_invalidated'

  #### Account Events ###
  # campaign events
  CAMPAIGN_TRIGGERED = 'campaign.triggered'

  # channel events
  WEBWIDGET_TRIGGERED = 'webwidget.triggered'

  # conversation events
  CONVERSATION_CREATED = 'conversation.created'
  CONVERSATION_UPDATED = 'conversation.updated'
  CONVERSATION_DELETED = 'conversation.deleted'
  CONVERSATION_READ = 'conversation.read'
  CONVERSATION_BOT_HANDOFF = 'conversation.bot_handoff'
  # FIXME: deprecate the opened and resolved events in future in favor of status changed event.
  CONVERSATION_OPENED = 'conversation.opened'
  CONVERSATION_RESOLVED = 'conversation.resolved'
  COSMOS_CONVERSATION_HANDED_OFF = 'cosmos.conversation.handed_off'
  COSMOS_CONVERSATION_RESOLVED = 'cosmos.conversation.resolved'
  COSMOS_RESPONSE_COMPLETED = 'cosmos.response.completed'
  COSMOS_RESPONSE_FAILED = 'cosmos.response.failed'

  CONVERSATION_STATUS_CHANGED = 'conversation.status_changed'
  CONVERSATION_CONTACT_CHANGED = 'conversation.contact_changed'
  CONVERSATION_UNREAD_COUNT_CHANGED = 'conversation.unread_count_changed'
  ASSIGNEE_CHANGED = 'assignee.changed'
  TEAM_CHANGED = 'team.changed'
  CONVERSATION_TYPING_ON = 'conversation.typing_on'
  CONVERSATION_TYPING_OFF = 'conversation.typing_off'
  CONVERSATION_MENTIONED = 'conversation.mentioned'
  CONVERSATION_PARTICIPANT_ADDED = 'conversation.participant_added'
  CONVERSATION_PARTICIPANT_REMOVED = 'conversation.participant_removed'

  # message events
  MESSAGE_CREATED = 'message.created'
  FIRST_REPLY_CREATED = 'first.reply.created'
  REPLY_CREATED = 'reply.created'
  MESSAGE_UPDATED = 'message.updated'

  # contact events
  CONTACT_CREATED = 'contact.created'
  CONTACT_UPDATED = 'contact.updated'
  CONTACT_MERGED = 'contact.merged'
  CONTACT_DELETED = 'contact.deleted'

  # contact events
  INBOX_CREATED = 'inbox.created'
  INBOX_UPDATED = 'inbox.updated'

  # help center article events
  ARTICLE_CREATED = 'article.created'
  ARTICLE_UPDATED = 'article.updated'
  ARTICLE_DELETED = 'article.deleted'

  # catalog events
  CATALOG_PRODUCT_CREATED = 'catalog.product.created'
  CATALOG_PRODUCT_UPDATED = 'catalog.product.updated'
  CATALOG_PRODUCT_DELETED = 'catalog.product.deleted'
  CATALOG_ORDER_CREATED = 'catalog.order.created'
  CATALOG_ORDER_UPDATED = 'catalog.order.updated'
  CATALOG_ORDER_STATUS_CHANGED = 'catalog.order.status_changed'

  # notification events
  NOTIFICATION_CREATED = 'notification.created'
  NOTIFICATION_DELETED = 'notification.deleted'
  NOTIFICATION_UPDATED = 'notification.updated'

  # agent events
  AGENT_ADDED = 'agent.added'
  AGENT_REMOVED = 'agent.removed'

  # inbox member events
  INBOX_MEMBER_ADDED = 'inbox.member_added'
  INBOX_MEMBER_REMOVED = 'inbox.member_removed'

  # copilot events
  COPILOT_MESSAGE_CREATED = 'copilot.message.created'
  COPILOT_MESSAGE_UPDATED = 'copilot.message.updated'
end
