class Cosmos::FaqSuggestionPolicy < ApplicationPolicy
  def index?
    true
  end

  def show?
    true
  end

  def update?
    @account_user.administrator?
  end

  def approve?
    update?
  end

  def dismiss?
    update?
  end
end
