class ConversationBuilder
  pattr_initialize [:params!, :contact_inbox!]

  def perform
    look_up_exising_conversation || create_new_conversation
  end

  private

  def look_up_exising_conversation
    return @contact_inbox.conversations.last if @contact_inbox.inbox.lock_to_single_conversation?

    # On WhatsApp the customer's messages go to their most recent unresolved conversation, also when it sits under
    # the other form of their number (with or without the Brazilian mobile 9), so a message sent to them (a template,
    # for one) joins it too instead of opening another.
    whatsapp_phone_conversations.where.not(status: :resolved).reorder(:last_activity_at, :id).last if @contact_inbox.inbox.whatsapp?
  end

  def whatsapp_phone_conversations
    inbox = @contact_inbox.inbox
    candidates = Whatsapp::PhoneNumberNormalizationService.new(inbox).phone_number_candidates(@contact_inbox.source_id)
    inbox.conversations.where(contact_id: @contact_inbox.contact_id, contact_inbox: inbox.contact_inboxes.where(source_id: candidates))
  end

  def create_new_conversation
    ::Conversation.create!(conversation_params)
  end

  def conversation_params
    additional_attributes = params[:additional_attributes]&.permit! || {}
    custom_attributes = params[:custom_attributes]&.permit! || {}
    status = params[:status].present? ? { status: params[:status] } : {}

    # TODO: temporary fallback for the old bot status in conversation, we will remove after couple of releases
    # commenting this out to see if there are any errors, if not we can remove this in subsequent releases
    # status = { status: 'pending' } if status[:status] == 'bot'
    {
      account_id: @contact_inbox.inbox.account_id,
      inbox_id: @contact_inbox.inbox_id,
      contact_id: @contact_inbox.contact_id,
      contact_inbox_id: @contact_inbox.id,
      additional_attributes: additional_attributes,
      custom_attributes: custom_attributes,
      snoozed_until: params[:snoozed_until],
      assignee_id: params[:assignee_id],
      team_id: params[:team_id]
    }.merge(status)
  end
end
