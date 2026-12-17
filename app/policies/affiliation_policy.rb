class AffiliationPolicy < ApplicationPolicy
  # See https://actionpolicy.evilmartians.io/#/writing_policies
  #
  def destroy?
    record.persisted? && admin? # we don't allow users to edit their own
  end

  def edit?
    record.persisted? && admin?
  end

  def update?
    edit?
  end

  def counts? = admin?

  # Scoping
  # See https://actionpolicy.evilmartians.io/#/scoping

  relation_scope do |relation|
    next relation if admin?
    if authenticated?
      relation.active
    end
  end
end
