# == Schema Information
#
# Table name: catalog_categories
#
#  id          :bigint           not null, primary key
#  active      :boolean          default(TRUE), not null
#  description :text
#  name        :string           not null
#  position    :integer          default(0), not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  account_id  :bigint           not null
#  parent_id   :bigint
#
# Indexes
#
#  index_catalog_categories_on_parent_id  (parent_id)
#  index_catalog_categories_uniqueness    (account_id, COALESCE(parent_id, (0)::bigint), lower((name)::text)) UNIQUE
#
class Catalog::Category < ApplicationRecord
  self.table_name = 'catalog_categories'

  # Rules by category also reach subcategories, down to this many levels.
  DESCENDANT_DEPTH = 3
  PATH_SEPARATOR = ' > '.freeze

  belongs_to :account
  belongs_to :parent, class_name: 'Catalog::Category', optional: true, inverse_of: :children
  has_many :children, class_name: 'Catalog::Category', foreign_key: :parent_id, dependent: :restrict_with_error, inverse_of: :parent
  has_many :products, class_name: 'Catalog::Product', dependent: :nullify, inverse_of: :category
  has_many :rule_categories, class_name: 'Catalog::RuleCategory', dependent: :delete_all
  has_many :coupon_categories, class_name: 'Catalog::CouponCategory', dependent: :delete_all

  validates :name, presence: true, uniqueness: { scope: [:account_id, :parent_id], case_sensitive: false }
  validate :parent_belongs_to_account_and_is_not_descendant

  scope :ordered, -> { order(:position, :name) }

  def self.with_descendant_ids(ids)
    ids = frontier = ids.to_set
    DESCENDANT_DEPTH.times do
      frontier = where(parent_id: frontier).pluck(:id).to_set - ids
      break if frontier.empty?

      ids |= frontier
    end
    ids
  end

  # "Furniture > Living room": finds or creates every level of the path.
  def self.find_or_create_by_path!(account, path)
    path.split(PATH_SEPARATOR.strip).map(&:strip).compact_blank.reduce(nil) do |parent, name|
      account.catalog_categories.where(parent: parent).where('LOWER(name) = ?', name.downcase).first ||
        account.catalog_categories.create!(parent: parent, name: name)
    end
  end

  def path
    [parent&.path, name].compact.join(PATH_SEPARATOR)
  end

  private

  def parent_belongs_to_account_and_is_not_descendant
    return if parent.nil?
    return errors.add(:parent, :invalid) if parent.account_id != account_id

    ancestor = parent
    while ancestor
      return errors.add(:parent, :invalid) if ancestor.id == id

      ancestor = ancestor.parent
    end
  end
end
