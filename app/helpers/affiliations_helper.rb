module AffiliationsHelper
  APP_ORGANIZATION_AFFILIATIONS_TITLE = "#{PageTitleHelper::APP_TITLE} affiliations".freeze

  def app_organization_affiliations_path(organization = Setting.app_organization)
    return unless organization

    affiliations_path(organization_id: organization.id, status: "Active")
  end
end
