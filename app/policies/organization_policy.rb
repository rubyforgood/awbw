class OrganizationPolicy < ApplicationPolicy
  # See https://actionpolicy.evilmartians.io/#/writing_policies
  #
  def index?
    admin? || profiles_visible_to_users?
  end

  def show?
    admin? || (profiles_visible_to_users? && record.published?)
  end

  def snapshot? = admin?

  def show_submitted_content?
    admin? || affiliated_with?
  end

  # How many members missed or dropped each event, beside the public attended count.
  def show_attendance_breakdown?
    admin? || affiliated_with?
  end

  # The "Show workshop logs" profile toggle hides the org's workshop logs from
  # affiliated users; admins always see them.
  def show_workshop_logs?
    admin? || (affiliated_with? && record.profile_show_workshop_logs?)
  end

  def populations_served?
    show?
  end


  # Scoping
  # See https://actionpolicy.evilmartians.io/#/scoping

  relation_scope do |relation|
    next relation if admin?
    next relation.none unless profiles_visible_to_users?
    relation.published
  end

  relation_scope(:affiliated) do |relation|
    next relation if admin?
    next relation.none unless user&.person_id

    relation.joins(:affiliations)
            .where(affiliations: { person_id: user.person_id })
  end

  relation_scope(:currently_affiliated) do |relation|
    next relation if admin?
    next relation.none unless user&.person_id

    relation.where(id: Affiliation.active.where(person_id: user.person_id).select(:organization_id))
  end

  private

  # Facilitators can preview org profiles everywhere but production, where
  # the feature stays off until launch. Admins have access regardless.
  def profiles_visible_to_users?
    authenticated? && !Rails.env.production? && facilitator?
  end

  def affiliated_with?
    return false unless user&.person_id
    record.affiliations.exists?(person_id: user.person_id)
  end
end
