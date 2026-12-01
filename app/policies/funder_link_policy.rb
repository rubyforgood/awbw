class FunderLinkPolicy < ApplicationPolicy
  # The slug in the URL opens the page; the access code opens the people's own words. Admins and the
  # funder's own signed-in people skip the code.
  authorize :slug, optional: true, allow_nil: true
  authorize :access_code, optional: true, allow_nil: true

  def show?
    admin? || slug_matches?
  end

  def unlock?
    show?
  end

  def read_people?
    admin? || funder_account? || (slug_matches? && record.code_matches?(access_code))
  end

  def share?
    admin?
  end

  private

  # Anyone with an active job at the funder org counts as the funder — knowingly loose for now.
  def funder_account?
    person_id = user&.person_id
    return false unless person_id

    funder = record.funder
    return funder.id == person_id if funder.is_a?(Person)

    Affiliation.jobs.active.exists?(person_id:, organization_id: funder.id)
  end

  def slug_matches?
    slug.present? && ActiveSupport::SecurityUtils.secure_compare(record.slug, slug)
  end
end
