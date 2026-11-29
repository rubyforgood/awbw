class EventStaffPolicy < ApplicationPolicy
  alias_rule :new?, to: :create?
  alias_rule :update?, :destroy?, to: :edit?

  def index? = admin?

  def create? = admin?

  def edit? = admin?
end
