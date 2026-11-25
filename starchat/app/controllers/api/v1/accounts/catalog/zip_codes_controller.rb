# The address of a CEP, to fill in an address form.
class Api::V1::Accounts::Catalog::ZipCodesController < Api::V1::Accounts::Catalog::BaseController
  def show
    address = Catalog::ZipLookupService.new(zip_code: params[:id]).perform
    return render json: { message: I18n.t('catalog.freight.zip_not_found', zip: params[:id]) }, status: :not_found unless address

    render json: address
  end
end
