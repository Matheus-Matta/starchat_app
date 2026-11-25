module Starchat::Concerns::Contact
  extend ActiveSupport::Concern
  included do
    belongs_to :company, optional: true, counter_cache: true
    has_many :campaign_recipients, dependent: :destroy_async
    has_one :catalog_customer_profile, class_name: 'Catalog::CustomerProfile', dependent: :delete
    has_many :catalog_addresses, -> { ordered }, class_name: 'Catalog::CustomerAddress', dependent: :delete_all, inverse_of: :contact
    # A sale stays when the contact goes; it keeps the customer's name and document.
    has_many :catalog_orders, class_name: 'Catalog::Order', dependent: :nullify

    after_commit :associate_company_from_email,
                 on: [:create, :update],
                 if: :should_associate_company?
    before_save :sync_company_name_from_company, if: :will_save_change_to_company_id?
    after_update_commit :record_company_activity, if: :saved_change_to_last_activity_at?
  end

  private

  def should_associate_company?
    # Only trigger if:
    # 1. Contact has an email
    # 2. Contact doesn't have a company yet
    # 3. Email was just set/changed
    # 4. Email was previously nil (first time getting email)
    # 5. The account has the Companies feature enabled
    # Feature check is last so unrelated contact updates short-circuit on the
    # cheap in-memory guards before touching the account (hot message-ingest path).
    email.present? &&
      company_id.nil? &&
      saved_change_to_email? &&
      saved_change_to_email.first.nil? &&
      account.feature_enabled?('companies')
  end

  def associate_company_from_email
    Contacts::CompanyAssociationService.new.associate_company_from_email(self)
  rescue StandardError => e
    Rails.logger.error("Failed to associate company for contact #{id}: #{e.message}")
    # Don't fail the contact save if the company association fails
  end

  def record_company_activity
    company&.record_activity_at!(last_activity_at) if last_activity_at.present?
  end

  def sync_company_name_from_company
    self.additional_attributes ||= {}

    if company_id.present?
      additional_attributes['company_name'] = company&.name
    else
      additional_attributes.delete('company_name')
    end
  end
end
