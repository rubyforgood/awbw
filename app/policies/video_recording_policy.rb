class VideoRecordingPolicy < ApplicationPolicy
  # See https://actionpolicy.evilmartians.io/#/writing_policies
  #
  def index?
    true
  end

  def show?
    admin? || record.publicly_visible? || (member? && record.published?)
  end

  # Scoping
  # See https://actionpolicy.evilmartians.io/#/scoping
  #
  relation_scope do |relation|
    next relation if admin?
    if member?
      relation.published
    else
      relation.publicly_visible
    end
  end
end
