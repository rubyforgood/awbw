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

    it "compares portal, FileMaker and spreadsheet counts" do
      get reconcile_facilitator_counts_path
      expect(response).to be_successful
      expect(response.body).to include("Spreadsheets", ERB::Util.html_escape(affiliations_path(kind: "facilitator", active_year: 2021)))
    end
  end
end
