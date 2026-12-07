class BookmarkPolicy < ApplicationPolicy
  # See https://actionpolicy.evilmartians.io/#/writing_policies

  def index?
    admin?
  end

  def personal?
    admin? || member?
  end

  def tally?
    admin?
  end

  def create?
    admin? || member?
  end

  def update?
    if record
      admin? || owner?
    else
      admin? || member?
    end
  end

  def destroy?
    record.persisted? && (admin? || owner?)
  end

  # Scoping
  # See https://actionpolicy.evilmartians.io/#/scoping

  relation_scope do |relation|
    next relation if admin?
    relation.where(user: user)
  end
end
