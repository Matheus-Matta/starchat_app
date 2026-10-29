class Api::V1::Accounts::Catalog::ImportsController < Api::V1::Accounts::Catalog::BaseController
  DATA_TYPE = 'catalog_products'.freeze
  ALLOWED_EXTENSIONS = %w[csv xlsx xls].freeze

  def index
    @imports = Current.account.data_imports.where(data_type: DATA_TYPE).order(created_at: :desc).limit(20)
  end

  def create
    file = params.require(:import_file)
    extension = File.extname(file.original_filename.to_s).delete_prefix('.').downcase
    unless ALLOWED_EXTENSIONS.include?(extension)
      return render json: { error: I18n.t('errors.catalog.import.invalid_file') }, status: :unprocessable_entity
    end

    @import = Current.account.data_imports.create!(data_type: DATA_TYPE, initiated_by: Current.user)
    @import.import_file.attach(file)
    Catalog::ImportJob.perform_later(@import)
  end
end
