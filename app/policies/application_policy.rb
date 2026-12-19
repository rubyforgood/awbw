class ApplicationPolicy < ActionPolicy::Base
  # Read more about authorization context: https://actionpolicy.evilmartians.io/#/authorization_context

  authorize :user, optional: true, allow_nil: true

  default_rule :manage?
  alias_rule :index?, :show?, :new?, :create?, :edit?, :update?, to: :manage?

  def manage?
    admin?
  end

  def destroy?
    record.persisted? && manage?
  end

  def dedupe?
    admin?
  end

  private
  # Define shared methods useful for most policies.

  def super_admin?
    return @super_admin if defined?(@super_admin)

    @super_admin = user&.super_user? || user&.has_role?(:super_admin)
  end

  def admin?
    super_admin?
  end

  def member?
    return @member if defined?(@member)

    @member = user&.has_role?(:member) || user&.paid_member? || false
  end

  # The account floor: profile, password, and self-service membership.
  def basic?
    return @basic if defined?(@basic)

    @basic = user&.basic_access? || false
  end

  def authenticated? = user.present?

  def facilitator?
    return @facilitator if defined?(@facilitator)

    @facilitator = user&.person_id.present? && Affiliation.facilitators.active.exists?(person_id: user.person_id)
  end

  def credited_author?
    return false unless user&.person_id
    [ record.try(:author_id), record.try(:co_author_id) ].compact.include?(user.person_id)
  end

  def owner?
    return false unless user
    if record.respond_to?(:created_by_id)
      record.created_by_id == user.id
    elsif record.respond_to?(:user_id)
      record.user_id == user.id
    else
      false
    end
  end
end
