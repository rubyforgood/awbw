class GrantPeriodPolicy < ApplicationPolicy
  # Admin-only, like grants; all default rules resolve to manage? (admin?).

  relation_scope do |relation|
    next relation if admin?

    relation.none
  end
end
