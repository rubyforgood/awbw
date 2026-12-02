module AffiliationServices
  # ADR-0011 layer 4, dedupe: folds each job affiliation ImportPeopleToOrgs made into the portal
  # one it duplicates, the way DedupeImportedPersonnel folds Facilitator ones. A duplicate is the
  # same person, org and title (ignoring case; untitled matches only untitled) over the same
  # stretch; a pair whose open/ended state disagrees is listed for staff.
  class DedupeImportedPeopleToOrgs < DedupeImportedPersonnel
    private

    def kind = Affiliation.jobs

    def imported_affiliations = kind.with_code_in_archive(FmPeopleToOrganization)

    def archive_label = "FileMaker people-to-organizations"

    def same_role?(portal, imported)
      portal.title.to_s.casecmp?(imported.title.to_s)
    end
  end
end
