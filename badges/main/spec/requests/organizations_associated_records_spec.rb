require "rails_helper"

RSpec.describe "Organization edit associated records", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:organization) { create(:organization) }

  before { sign_in admin }

  it "links to the grants the organization funded" do
    create(:grant, funder: organization)

    get edit_organization_path(organization)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Grants (as funder)")
    expect(response.body).to include(CGI.escapeHTML(grants_path(funder_id: organization.id, funder_type: "Organization")))
  end

  it "links to the profile data requests about the organization" do
    create(:profile_change_request, :organization_name, organization: organization)
    affiliation = create(:affiliation, organization: organization)
    create(:profile_change_request, person: affiliation.person, affiliation: affiliation)
    create(:profile_change_request, :organization_name)

    get edit_organization_path(organization)

    expect(Capybara.string(response.body)).to have_link(
      href: profile_change_requests_path(organization_id: organization.id, status: "pending"), text: /Profile data requests\s*2/
    )
  end

  it "keeps the other administrative cards filtered to the organization" do
    get edit_organization_path(organization)

    expect(response.body).to include(event_registrations_path(organization_id: organization.id))
    expect(response.body).to include(workshop_logs_path(organization_id: organization.id))
  end
end
