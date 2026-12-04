class UserPolicy < ApplicationPolicy
  # See https://actionpolicy.evilmartians.io/#/writing_policies

  def index? = admin?
  def show? = admin? # later: show? || own_account?
  def new? = admin?
  def create? = admin?
  def edit? = admin?
  def update? = admin?
  def destroy? = record.persisted? && admin? && record.person_id.blank? && !has_ahoy_records?
  def toggle_lock_status? = admin?
  def confirm_email? = admin?
  def confirm_email_change? = admin?
  def process_email_change? = admin?
  def confirm_email_manual? = admin?
  def process_email_manual? = admin?
  def send_invite? = admin?
  def revoke_access? = admin? && record.basic_access? && !record.higher_access?
  def search? = admin?
  def change_password? = authenticated?
  def update_password? = authenticated?
  def own_account? = user == record

  relation_scope do |relation|
    next relation if admin?
    relation.where(id: user.id)
  end

  relation_scope(:colleagues) do |relation|
    next relation.has_access if admin?

    colleague_person_ids = Affiliation.where(
      organization_id: user.organization_ids
    ).select(:person_id)
    relation.where(person_id: colleague_person_ids).or(relation.where(id: user.id))
  end

  private

  def has_ahoy_records?
    Ahoy::Visit.where(user_id: record.id).exists? ||
      Ahoy::Event.where(user_id: record.id).exists?
  end
end
