require "rails_helper"

RSpec.describe "Facilitator counts", type: :request do
  let(:admin) { create(:user, :admin) }

  it "is admin-only" do
    sign_in create(:user)
    get facilitator_counts_path
    expect(response).to redirect_to(root_path)
    get reconcile_facilitator_counts_path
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

    it "lets staff switch the LA County, US states and countries columns off" do
      get facilitator_counts_path
      page = Capybara.string(response.body)
      expect(page).to have_css("[data-column-toggle-group-value='la_county']")
      expect(page).to have_css("td[data-column-toggle-col='la_county']", count: 2 * FacilitatorCounts.new.rows.size)
      expect(page).to have_css("[data-column-toggle-group-value='us_states']")
      expect(page).to have_css("td[data-column-toggle-col='us_states']", count: FacilitatorCounts.new.rows.size)
      expect(page).to have_css("td[data-column-toggle-col='countries']", count: FacilitatorCounts.new.rows.size)
    end

    it "compares portal and FileMaker counts" do
      FmPersonnel.create!(fm_id: "PS1", data: { "PersonID" => "001", "ProjectID" => "P1", "DateEntered" => "03/01/2021" })
      get reconcile_facilitator_counts_path
      expect(response).to be_successful
      expect(response.body).to include("Portal vs FileMaker", ERB::Util.html_escape(affiliations_path(kind: "facilitator", start_year: 2021)))
    end
  end
end
