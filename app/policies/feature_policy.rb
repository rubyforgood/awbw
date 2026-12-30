class FeaturePolicy < ApplicationPolicy
  # Anyone signed in can view; the inherited `manage?` rule keeps create/edit/destroy admin-only.
  def index?
    admin? || member?
  end

  def show?
    return true if admin?
    return false unless member?

    record.published? && !record.admin_only?
  end

  relation_scope do |relation|
    next relation if admin?
    next relation.none unless member?

    relation.published.readable_by_non_admins
  end
end
