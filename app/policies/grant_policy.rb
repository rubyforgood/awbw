class GrantPolicy < ApplicationPolicy
  # Grants are an admin-only resource; all default rules resolve to manage? (admin?).

  # The funder impact pages. Admin-only while they're previewed; funders get access later.
  def showcase?
    admin?
  end

  relation_scope do |relation|
    next relation if admin?

    relation.none
  end
end
