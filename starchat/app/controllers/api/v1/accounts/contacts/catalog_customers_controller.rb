# What selling to the contact needs: person type, CPF or CNPJ and their addresses.
class Api::V1::Accounts::Contacts::CatalogCustomersController < Api::V1::Accounts::Contacts::BaseController
  include ::Catalog::FeatureCheck

  def show
    @profile = @contact.catalog_customer_profile || @contact.build_catalog_customer_profile(account: Current.account)
  end

  def update
    @profile = @contact.catalog_customer_profile || @contact.build_catalog_customer_profile(account: Current.account)
    @profile.assign_attributes(params.require(:catalog_customer).permit(:person_type, :document, :billing_same_as_delivery))
    @profile.document_source = Current.user ? 'agent' : 'api' if @profile.document_changed?
    @profile.save!
    Catalog::CartFreightJob.perform_later(@contact) if @profile.saved_change_to_billing_same_as_delivery?
    render :show
  end
end
