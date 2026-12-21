require "rails_helper"

RSpec.describe "Returning to an organization snapshot", type: :system do
  before do
    driven_by(:selenium_chrome_headless)
    sign_in create(:user, :admin)
  end

  it "reopens the snapshot on the page it was opened from" do
    organization = create(:organization, name: "Harbor House")
    create(:affiliation, :facilitator, organization:, start_date: 1.year.ago)

    visit organization_path(organization)
    find("h1 a[href='#{organization_snapshot_path(organization)}']").click
    within("dialog[open]") { find("a[aria-label='1 Active']").click }
    expect(page).to have_text("People (1)")

    click_link "← Harbor House snapshot"

    expect(page).to have_current_path(organization_path(organization, SnapshotReturnPath::PARAM => organization.id))
    expect(page).to have_css("dialog[open]", text: "Facilitators")
  end
end
