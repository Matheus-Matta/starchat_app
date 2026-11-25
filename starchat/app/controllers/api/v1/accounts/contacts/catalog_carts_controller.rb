# The carts a contact built, from the conversations the agent can see, newest first.
class Api::V1::Accounts::Contacts::CatalogCartsController < Api::V1::Accounts::Contacts::BaseController
  include ::Catalog::FeatureCheck

  RESULTS_LIMIT = 20

  def index
    conversations = Conversations::PermissionFilterService.new(
      Current.account.conversations.where(contact_id: @contact.id), Current.user, Current.account
    ).perform
    @carts = Catalog::Cart.where(conversation_id: conversations.select(:id)).includes(:items, :conversation)
                          .order(updated_at: :desc).limit(RESULTS_LIMIT)
  end
end
