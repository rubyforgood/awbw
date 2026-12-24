class FunderLinkPolicy < ApplicationPolicy
  # The slug in the URL opens the page; the access code opens the people's own words.
  # Roles that see every funder's people skip the code.
  authorize :slug, optional: true, allow_nil: true
  authorize :access_code, optional: true, allow_nil: true

  def show?
    admin? || slug_matches?
  end

  def unlock?
    show?
  end

  def read_people?
    skip_access_code? || (slug_matches? && record.code_matches?(access_code))
  end

  def skip_access_code?
    admin?
  end

  def share?
    admin?
  end

  private

  def slug_matches?
    slug.present? && ActiveSupport::SecurityUtils.secure_compare(record.slug, slug)
  end
end
