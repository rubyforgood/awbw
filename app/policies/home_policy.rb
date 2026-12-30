class HomePolicy < ApplicationPolicy
  def index?
    true
  end

  relation_scope do |relation|
    if admin? || member?
      relation.featured
    else
      relation.publicly_featured
    end
  end
end
