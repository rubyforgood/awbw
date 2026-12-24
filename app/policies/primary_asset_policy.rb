class PrimaryAssetPolicy < ApplicationPolicy
  # See https://actionpolicy.evilmartians.io/#/writing_policies
  #
  # override or add new rules here that are not defined in ApplicationPolicy
  #
  # TODO check the policy of the record that owns this asset
  def show?    = admin?
  def create?  = admin? || member?
  def edit?    = admin?
  def update?  = admin? || member?
  def destroy? = record.persisted? && admin?
end
