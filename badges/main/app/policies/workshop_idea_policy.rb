class WorkshopIdeaPolicy < ApplicationPolicy
  # See https://actionpolicy.evilmartians.io/#/writing_policies

  def index?
    admin?
  end

  def new?
    admin? || submissions_open?
  end

  def create?
    admin? || submissions_open?
  end

  def update?
    admin?# || owner?
  end

  def show?
    admin? || owner? || credited_author?
  end

  # Scoping
  # See https://actionpolicy.evilmartians.io/#/scoping

  relation_scope do |relation|
    next relation if admin?
    relation.none
  end

  private

  def submissions_open?
    authenticated? && !Rails.env.production?
  end
end
