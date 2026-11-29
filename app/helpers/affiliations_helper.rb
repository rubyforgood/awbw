module AffiliationsHelper
  def staff_affiliations_path(organization = Setting.app_organization)
    return unless organization

    affiliations_path(organization_id: organization.id, status: "Active")
  end
end
