require "rails_helper"

RSpec.describe "Facilitator counts", type: :request do
  let(:admin) { create(:user, :admin) }

  it "is admin-only" do
    sign_in create(:user)
    get facilitator_counts_path
    expect(response).to redirect_to(root_path)
  end

  context "as an admin" do
    before do
      sign_in admin
      create(:affiliation, type: "facilitator", start_date: Date.new(2021, 3, 1))
    end

    it "links each yearly count to the affiliations behind it" do
      get facilitator_counts_path
      expect(response).to be_successful
      expect(response.body).to include(ERB::Util.html_escape(affiliations_path(kind: "facilitator", active_year: 2021)))
    end

    it "hides the LA County, US states and countries columns until staff switch them on" do
      get facilitator_counts_path
      page = Capybara.string(response.body)
      expect(page).to have_css("[data-column-toggle-group-value='la_county']")
      expect(page).to have_css("td.hidden[data-column-toggle-col='la_county']", count: 2 * FacilitatorCounts.new.rows.size)
      expect(page).to have_css("[data-column-toggle-group-value='us_states']")
      expect(page).to have_css("td.hidden[data-column-toggle-col='us_states']", count: FacilitatorCounts.new.rows.size)
      expect(page).to have_css("td.hidden[data-column-toggle-col='countries']", count: FacilitatorCounts.new.rows.size)
    end

    it "is linked from the event reports hub, and its back link returns there" do
      get reports_events_path
      hub = Capybara.string(response.body)
      expect(hub).to have_link("Yearly counts →", href: facilitator_counts_path(show: "facilitators", return_to: "event_reports"))
      expect(hub).to have_link("Yearly counts →", href: facilitator_counts_path(show: "programs", return_to: "event_reports"))

      get facilitator_counts_path(return_to: "event_reports")
      expect(Capybara.string(response.body)).to have_link("← Event reports", href: reports_events_path)
    end

    it "opens with only facilitator or only program columns when asked" do
      get facilitator_counts_path(show: "facilitators")
      page = Capybara.string(response.body)
      expect(page).to have_css("tr#year-2021 td.hidden[data-column-toggle-col='programs']", count: 4)
      expect(page).to have_no_css("tr#year-2021 td.hidden[data-column-toggle-col='facilitators']")

      get facilitator_counts_path(show: "programs")
      page = Capybara.string(response.body)
      expect(page).to have_css("tr#year-2021 td.hidden[data-column-toggle-col='facilitators']", count: 3)
      expect(page).to have_no_css("tr#year-2021 td.hidden[data-column-toggle-col='programs']")
    end

    it "says the years before 2026 are estimates" do
      get facilitator_counts_path
      expect(Capybara.string(response.body)).to have_text("Years before 2026 come from FileMaker, so treat them as estimates.")
    end

    it "links back to affiliations by default" do
      get facilitator_counts_path
      expect(Capybara.string(response.body)).to have_link("← Affiliations", href: affiliations_path)
    end

    it "leaves FileMaker's counts out until its switch turns them on" do
      expect(FilemakerFacilitatorCounts).not_to receive(:new)
      get facilitator_counts_path(show: "programs")
      page = Capybara.string(response.body)
      expect(page).to have_link("FileMaker", href: facilitator_counts_path(show: "programs", filemaker: "1"))
      expect(page).to have_no_css("[data-column-toggle-col='filemaker']")
    end

    it "shows FileMaker's counts under the portal's when its switch is on" do
      FmPersonnel.create!(fm_id: "PS1", data: { "PersonID" => "001", "ProjectID" => "P1", "DateEntered" => "03/01/2021", "Status" => "Active" })
      get facilitator_counts_path(filemaker: "1")
      page = Capybara.string(response.body)
      expect(page).to have_link("FileMaker", href: facilitator_counts_path)
      expect(page.find("tr#year-2021")).to have_css("[data-column-toggle-col='filemaker']:not(.hidden)", text: "FM 1", count: 3)
    end
  end
end
