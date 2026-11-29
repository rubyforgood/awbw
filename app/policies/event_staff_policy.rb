class EventStaffPolicy < ApplicationPolicy
  alias_rule :new?, to: :create?

  def index? = admin?

  def create? = admin?
end
