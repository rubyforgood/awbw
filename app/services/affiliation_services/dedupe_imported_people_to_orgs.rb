module AffiliationServices
  # ADR-0011 layer 5, for job affiliations: folds each one ImportPeopleToOrgs made into the portal
  # one it duplicates, the way DedupeImportedPersonnel folds Facilitator ones. A duplicate is the
  # same person and org over the same stretch, with the same title (ignoring case) or, for an
  # untitled import, any title; the portal row keeps its own. A pair whose open/ended state
  # disagrees is listed for staff.
  class DedupeImportedPeopleToOrgs < DedupeImportedPersonnel
    private

    def kind = Affiliation.jobs

    def imported_affiliations = kind.with_code_in_archive(FmPeopleToOrganization)

    def archive_label = "FileMaker people-to-organizations"

    def same_role?(portal, imported)
      imported.title.blank? || portal.title.to_s.casecmp?(imported.title.to_s)
    end
  end
end
