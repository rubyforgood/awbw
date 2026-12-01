class FunderLinkPolicy < ApplicationPolicy
  # The slug in the URL opens the page; the access code (or being an admin) opens the people's own words.
  authorize :slug, optional: true, allow_nil: true
  authorize :access_code, optional: true, allow_nil: true

  def show?
    admin? || slug_matches?
  end

  def unlock?
    show?
  end

  def read_people?
    admin? || (slug_matches? && record.code_matches?(access_code))
  end

  def share?
    admin?
  end

  private

  def slug_matches?
    slug.present? && ActiveSupport::SecurityUtils.secure_compare(record.slug, slug)
  end
end
