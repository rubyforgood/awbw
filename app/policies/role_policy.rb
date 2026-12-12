class RolePolicy < ApplicationPolicy
  alias_rule :create?, :destroy?, to: :manage?

  def manage? = admin?
end
