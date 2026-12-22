require "rails_helper"

RSpec.describe "Returning from an organization snapshot's list", type: :system do
  before do
    driven_by(:selenium_chrome_headless)
    sign_in create(:user, :admin)
  end

  it "highlights the organization's row on the page the snapshot was opened from" do
    organization = create(:organization, name: "Harbor House")
    create(:affiliation, :facilitator, organization:, start_date: 1.year.ago)

    visit organizations_path(query: "Harbor")
    find("a[href='#{organization_snapshot_path(organization)}']").click
    within("dialog[open]") { find("a[aria-label='1 Active']").click }
    click_link "← Back"

    expect(page).to have_css("tr#organization-row-#{organization.id}.ring-yellow-500", text: "Harbor House")
    expect(page).to have_no_css("dialog[open]")
  end
end
