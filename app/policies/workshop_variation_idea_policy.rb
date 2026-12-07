class WorkshopVariationIdeaPolicy < ApplicationPolicy
  # See https://actionpolicy.evilmartians.io/#/writing_policies

  def index?
    admin?
  end

  def show?
    admin? || owner? || credited_author?
  end

  def new?
    admin? || member?
  end

  def create?
    admin? || member?
  end

  def edit?
    admin?
  end

  def update?
    admin?
  end

  def destroy?
    record.persisted? && admin?
  end

  private

  # Scoping
  # See https://actionpolicy.evilmartians.io/#/scoping

  relation_scope do |relation|
    next relation if admin?
    basic? ? relation.where(created_by_id: user.id) : relation.none
  end
end
