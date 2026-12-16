class ContinuingEducationRegistrationPolicy < ApplicationPolicy
  # Registrants manage their license via the public CE callout - not this policy.
  alias_rule :index?, :show?, :new?, :create?, :edit?, :update?, :destroy?, to: :manage?

  def manage? = admin?

  relation_scope do |relation|
    admin? ? relation : relation.none
  end
end
