class Api::V1::Accounts::ContactsController < Api::V1::Accounts::BaseController
  wrap_parameters format: []

  include Sift
  sort_on :email, type: :string
  sort_on :name, internal_name: :order_on_name, type: :scope, scope_params: [:direction]
  sort_on :phone_number, type: :string
  sort_on :last_activity_at, internal_name: :order_on_last_activity_at, type: :scope, scope_params: [:direction]
  sort_on :created_at, internal_name: :order_on_created_at, type: :scope, scope_params: [:direction]
  sort_on :company_name, internal_name: :order_on_company_name, type: :scope, scope_params: [:direction]
  sort_on :city, internal_name: :order_on_city, type: :scope, scope_params: [:direction]
  sort_on :country, internal_name: :order_on_country_name, type: :scope, scope_params: [:direction]

  RESULTS_PER_PAGE = 15

  before_action :check_authorization
  before_action :set_current_page, only: [:index, :active, :search, :filter]
  before_action :fetch_contact, only: [:show, :update, :destroy, :avatar, :contactable_inboxes, :destroy_custom_attributes, :transcript]
  before_action :set_include_contact_inboxes, only: [:index, :active, :search, :filter, :show, :update]

  def index
    @contacts = fetch_contacts(resolved_contacts)
    @contacts_count = @contacts.total_count
  end

  def search
    render json: { error: 'Specify search string with parameter q' }, status: :unprocessable_entity if params[:q].blank? && return

    contacts = Current.account.contacts.where(
      'name ILIKE :search OR email ILIKE :search OR phone_number ILIKE :search OR contacts.identifier LIKE :search',
      search: "%#{params[:q].strip}%"
    )
    @contacts = fetch_contacts_with_has_more(contacts)
  end

  def import
    return render json: { error: I18n.t('errors.contacts.import.failed') }, status: :unprocessable_entity if params[:import_file].blank?

    source_params = { source_provider: 'csv', import_file: params[:import_file] }
    data_import = DataImports::CreationService.new(account: Current.account, initiated_by: Current.user, source_params: source_params).perform
    return render json: { error: 'Another data import is already in progress.' }, status: :unprocessable_entity unless data_import

    head :ok
  rescue ArgumentError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def export
    format = export_file_format
    filter_params = { payload: params.permit!['payload'], label: params.permit!['label'] }
    Account::ContactsExportJob.perform_later(Current.account.id, Current.user.id, filter_params, format)
    head :ok, message: I18n.t('errors.contacts.export.success')
  rescue ArgumentError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def export_download
    format = export_file_format
    payload = export_download_payload
    return if performed?

    filter_params = { payload: payload, label: params['label'] }

    if format == 'xlsx'
      data = Contacts::ExportXlsxService.new(Current.account, Current.user, filter_params).generate
      send_data data,
                filename: "#{Current.account.name}_#{Current.account.id}_contacts.xlsx",
                type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                disposition: 'attachment'
    else
      data = Contacts::ExportCsvService.new(Current.account, Current.user, filter_params).generate
      send_data data,
                filename: "#{Current.account.name}_#{Current.account.id}_contacts.csv",
                type: 'text/csv',
                disposition: 'attachment'
    end
  end

  # returns online contacts
  def active
    contacts = Current.account.contacts.where(id: ::OnlineStatusTracker
                  .get_available_contact_ids(Current.account.id))
    @contacts = fetch_contacts(contacts)
    @contacts_count = @contacts.total_count
  end

  def show; end

  def filter
    result = ::Contacts::FilterService.new(Current.account, Current.user, params.permit!).perform
    contacts = result[:contacts]
    @contacts_count = result[:count]
    @contacts = fetch_contacts(contacts)
  rescue CustomExceptions::CustomFilter::InvalidAttribute,
         CustomExceptions::CustomFilter::InvalidOperator,
         CustomExceptions::CustomFilter::InvalidQueryOperator,
         CustomExceptions::CustomFilter::InvalidValue => e
    render_could_not_create_error(e.message)
  end

  def contactable_inboxes
    @all_contactable_inboxes = Contacts::ContactableInboxesService.new(
      contact: @contact,
      only_existing: ActiveModel::Type::Boolean.new.cast(params[:only_existing])
    ).get
    @contactable_inboxes = @all_contactable_inboxes.select { |contactable_inbox| policy(contactable_inbox[:inbox]).show? }
  end

  # TODO : refactor this method into dedicated contacts/custom_attributes controller class and routes
  def destroy_custom_attributes
    @contact.custom_attributes = @contact.custom_attributes.excluding(params[:custom_attributes])
    @contact.save!
  end

  def create
    ActiveRecord::Base.transaction do
      @contact = Current.account.contacts.new(
        permitted_params.except(:avatar_url, :inbox_id, :source_id, :inbox_ids).merge(contact_type: :lead)
      )
      @contact.save!
      @contact_inbox = build_contact_inbox
      process_avatar_from_url
    end
  end

  def update
    ActiveRecord::Base.transaction do
      @contact.assign_attributes(contact_update_params)
      Contacts::CompanyAssociationService.new.associate_company_from_name(@contact) if params[:resolve_legacy_company].to_s == 'true'
      @contact.save!
    end

    # Suporta inbox_ids tanto na raiz quanto aninhado no contato
    inbox_ids = params[:inbox_ids] || params.dig(:contact, :inbox_ids)

    if inbox_ids.is_a?(Array)
      add_new_contact_inboxes(inbox_ids)
    else
      build_contact_inbox
    end
    process_avatar_from_url
    @contact.reload
  end

  def destroy
    if ::OnlineStatusTracker.get_presence(
      @contact.account.id, 'Contact', @contact.id
    )
      return render json: { message: I18n.t('contacts.online.delete', contact_name: @contact.name.capitalize) }, status: :unprocessable_entity
    end

    @contact.destroy!
    head :ok
  end

  def avatar
    @contact.avatar.purge if @contact.avatar.attached?
    @contact
  end

  def transcript
    conversations = @contact.conversations
                            .includes(messages: [:sender, { attachments: [{ file_attachment: [:blob] }] }])
                            .order(created_at: :asc)
                            .to_a
    return render json: { error: 'No conversations found' }, status: :unprocessable_entity if conversations.empty?

    if request.get?
      contact_name = @contact.name.parameterize(separator: '_')
      content = build_text_transcript(@contact, conversations)
      send_data content,
                filename: "transcript-#{contact_name}-todas.txt",
                type: 'text/plain; charset=utf-8',
                disposition: 'attachment'
    else
      email = params[:email]
      return render json: { error: 'Email is required' }, status: :unprocessable_entity if email.blank?

      ConversationReplyMailer.with(account: Current.account)
                             .contact_bulk_transcript(@contact, conversations, email)
                             &.deliver_later
      head :ok
    end
  end

  private

  # `format` is a reserved Rails routing/content-negotiation key - Api::BaseController
  # declares `respond_to :json`, so an unrecognized params[:format] (e.g. "xlsx") gets
  # silently rewritten to "json" before the action runs. Using a differently-named param
  # avoids that collision so the requested export file format actually reaches us.
  def export_file_format
    params['export_format'].presence_in(%w[csv xlsx]) || 'csv'
  end

  # GET query strings flatten array indices (payload[0][values][0]=x) into nested
  # hashes instead of arrays, breaking FilterService. The filter payload is sent
  # JSON-encoded in a single param here so it parses identically to the POST /export body.
  def export_download_payload
    return [] if params[:payload].blank?

    JSON.parse(params[:payload]).map(&:with_indifferent_access)
  rescue JSON::ParserError
    render_error({ error: I18n.t('errors.contacts.export.failed') }, :unprocessable_entity)
    nil
  end

  # Only adds new inboxes. Existing associations are immutable through this endpoint
  # to prevent accidental removal of conversation history.
  def add_new_contact_inboxes(inbox_ids)
    target_ids = inbox_ids.map(&:to_i).uniq
    existing_inbox_ids = @contact.contact_inboxes.pluck(:inbox_id)
    new_inbox_ids = target_ids - existing_inbox_ids

    return if new_inbox_ids.empty?

    Current.account.inboxes.where(id: new_inbox_ids).find_each do |inbox|
      ContactInboxBuilder.new(contact: @contact, inbox: inbox).perform
    rescue StandardError => e
      Rails.logger.error "Failed to create contact inbox: #{e.message}"
    end
  end

  # TODO: Move this to a finder class
  def resolved_contacts
    return @resolved_contacts if @resolved_contacts

    @resolved_contacts = Current.account.contacts.resolved_contacts(use_crm_v2: Current.account.feature_enabled?('crm_v2'))

    @resolved_contacts = @resolved_contacts.tagged_with(params[:labels], any: true) if params[:labels].present?
    @resolved_contacts
  end

  def set_current_page
    @current_page = params[:page] || 1
  end

  def fetch_contacts(contacts)
    # Build includes hash to avoid separate query when contact_inboxes are needed
    includes_hash = { avatar_attachment: [:blob] }
    includes_hash[:contact_inboxes] = { inbox: :channel } if @include_contact_inboxes

    filtrate(contacts)
      .includes(includes_hash)
      .page(@current_page)
      .per(RESULTS_PER_PAGE)
  end

  def fetch_contacts_with_has_more(contacts)
    includes_hash = { avatar_attachment: [:blob] }
    includes_hash[:contact_inboxes] = { inbox: :channel } if @include_contact_inboxes

    # Calculate offset manually to fetch one extra record for has_more check
    offset = (@current_page.to_i - 1) * RESULTS_PER_PAGE
    results = filtrate(contacts)
              .includes(includes_hash)
              .offset(offset)
              .limit(RESULTS_PER_PAGE + 1)
              .to_a

    @has_more = results.size > RESULTS_PER_PAGE
    results = results.first(RESULTS_PER_PAGE) if @has_more
    @contacts_count = results.size
    results
  end

  def build_contact_inbox
    return if params[:inbox_id].blank?

    inbox = Current.account.inboxes.find(params[:inbox_id])
    ContactInboxBuilder.new(
      contact: @contact,
      inbox: inbox,
      source_id: params[:source_id]
    ).perform
  end

  def permitted_params
    permitted_params = params.permit(:name, :identifier, :email, :phone_number, :avatar, :blocked, :avatar_url, :inbox_id, :source_id,
                                     inbox_ids: [], responsible_agent_ids: [], additional_attributes: {}, custom_attributes: {})
    return permitted_params unless Current.account.feature_enabled?('companies') && params.key?(:company_id)

    company_id = params[:company_id]
    permitted_params.merge(company_id: company_id.present? ? Current.account.companies.find(company_id).id : nil)
  end

  def contact_custom_attributes
    return @contact.custom_attributes.merge(permitted_params[:custom_attributes]) if permitted_params[:custom_attributes]

    @contact.custom_attributes
  end

  def contact_additional_attributes
    return @contact.additional_attributes.merge(permitted_params[:additional_attributes]) if permitted_params[:additional_attributes]

    @contact.additional_attributes
  end

  def contact_update_params
    permitted_params.except(:custom_attributes, :avatar_url, :inbox_id, :source_id, :inbox_ids)
                    .merge({ custom_attributes: contact_custom_attributes })
                    .merge({ additional_attributes: contact_additional_attributes })
  end

  def set_include_contact_inboxes
    @include_contact_inboxes = if params[:include_contact_inboxes].present?
                                 params[:include_contact_inboxes] == 'true'
                               else
                                 true
                               end
  end

  def fetch_contact
    contact_scope = Current.account.contacts
    contact_scope = contact_scope.includes(contact_inboxes: [:inbox]) if @include_contact_inboxes
    @contact = contact_scope.find(params[:id])
  end

  def process_avatar_from_url
    ::Avatar::AvatarFromUrlJob.perform_later(@contact, params[:avatar_url]) if params[:avatar_url].present?
  end

  def contact_details_lines(contact)
    attrs = contact.additional_attributes || {}
    company_name = contact.company&.name || attrs['company_name']
    city_country = [attrs['city'], attrs['country']].compact_blank.join(', ')

    [
      ['Nome', contact.name],
      ['E-mail', contact.email],
      ['Telefone', contact.phone_number],
      ['Empresa', company_name],
      ['Cidade/País', city_country],
      ['Descrição', attrs['description']],
      ['Etiquetas', contact.label_list.join(', ')],
      ['Criado em', contact.created_at&.strftime('%d/%m/%Y %H:%M:%S')],
      ['Última atividade', contact.last_activity_at&.strftime('%d/%m/%Y %H:%M:%S')]
    ].select { |_label, value| value.present? }
      .map { |label, value| "#{label.ljust(18)}:  #{value}" }
  end

  def build_text_transcript(contact, conversations)
    sep  = '=' * 80
    dash = '-' * 80
    now  = Time.current.strftime('%d/%m/%Y %H:%M:%S %Z')

    lines = [
      sep,
      'TRANSCRIPT COMPLETO DE CONVERSAS',
      sep,
      'DADOS DO CONTATO',
      dash,
      *contact_details_lines(contact),
      dash,
      "Total       :  #{conversations.size} conversa(s)",
      "Exportado   :  #{now}",
      sep,
      ''
    ]

    conversations.each_with_index do |conv, idx|
      msgs = conv.messages.chat.select(&:conversation_transcriptable?).sort_by(&:created_at)
      inbox_name = conv.inbox&.name || ''
      first_at = msgs.first&.created_at&.strftime('%d/%m/%Y %H:%M:%S') || now
      last_at  = msgs.last&.created_at&.strftime('%d/%m/%Y %H:%M:%S') || now

      lines << dash
      lines << "CONVERSA #{idx + 1} de #{conversations.size}  |  ##{conv.display_id}  |  #{inbox_name}"
      lines << "Período     :  #{first_at}  →  #{last_at}"
      lines << "Mensagens   :  #{msgs.size}"
      lines << dash
      lines << ''

      if msgs.empty?
        lines << '      (sem mensagens)'
      else
        msgs.each_with_index do |msg, midx|
          seq    = (midx + 1).to_s.rjust(3, '0')
          ts     = msg.created_at.strftime('%d/%m/%Y %H:%M:%S')
          role   = msg.incoming? ? 'CLIENTE' : 'AGENTE'
          sender = msg.sender&.try(:available_name) || msg.sender&.name || role
          lines << "[#{seq}] #{ts} | #{role} - #{sender}"
          lines << "      #{msg.content}" if msg.content.present?
          msg.attachments.each do |att|
            type_label = (att.file_type || 'file').upcase
            lines << "      [#{type_label}] #{att.file_url}"
          end
        end
      end
      lines << ''
    end

    lines.concat([sep, "Total de conversas : #{conversations.size}", "Exportado em       : #{now}", sep])
    lines.join("\n")
  end

  def render_error(error, error_status)
    render json: error, status: error_status
  end
end

Api::V1::Accounts::ContactsController.prepend_mod_with('Api::V1::Accounts::ContactsController')
