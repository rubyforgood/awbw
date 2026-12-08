require "rails_helper"

RSpec.describe "/workshop_monthly_reports", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:organization) { create(:organization) }
  let(:other_organization) { create(:organization) }
  let(:turbo_headers) { { "Turbo-Frame" => "workshop_monthly_reports_results" } }

  before { sign_in admin }

  describe "GET /index" do
    it "renders a successful response" do
      get workshop_monthly_reports_url
      expect(response).to be_successful
    end

    it "lists workshop monthly reports across organizations when no filter applied" do
      create(:workshop_monthly_report, organization: organization, date: Date.new(2026, 4, 1))
      create(:workshop_monthly_report, organization: other_organization, date: Date.new(2026, 3, 1))

      get workshop_monthly_reports_url, headers: turbo_headers
      expect(response.body).to include("Apr 2026")
      expect(response.body).to include("Mar 2026")
    end

    it "breaks the credited-author byline out of the results frame" do
      author = create(:person, first_name: "Lena", last_name: "Byline", profile_is_searchable: true)
      create(:workshop_monthly_report, organization: organization, author: author,
                              author_credit_preference: "full_name", date: Date.new(2026, 4, 1))

      get workshop_monthly_reports_url, headers: turbo_headers

      expect_frame_breakout(response.body, person_path(author))
    end

    it "filters by organization_id when provided" do
      create(:workshop_monthly_report, organization: organization, date: Date.new(2026, 4, 1))
      create(:workshop_monthly_report, organization: other_organization, date: Date.new(2026, 3, 1))

      get workshop_monthly_reports_url(organization_id: organization.id), headers: turbo_headers
      expect(response.body).to include("Apr 2026")
      expect(response.body).not_to include("Mar 2026")
    end

    it "still supports the nested organization route" do
      create(:workshop_monthly_report, organization: organization, date: Date.new(2026, 4, 1))
      create(:workshop_monthly_report, organization: other_organization, date: Date.new(2026, 3, 1))

      get organization_workshop_monthly_reports_url(organization), headers: turbo_headers
      expect(response).to be_successful
      expect(response.body).to include("Apr 2026")
      expect(response.body).not_to include("Mar 2026")
    end

    it "shows org-specific empty state when an organization is set" do
      get organization_workshop_monthly_reports_url(organization), headers: turbo_headers
      expect(response.body).to include("No workshop monthly reports for this organization yet")
    end

    it "shows generic empty state when no organization is set" do
      get workshop_monthly_reports_url, headers: turbo_headers
      expect(response.body).to include("No workshop monthly reports found")
    end
  end

  describe "GET /show" do
    let(:report) { create(:workshop_monthly_report, organization: organization, date: Date.new(2026, 4, 1)) }

    it "renders a successful response" do
      get workshop_monthly_report_url(report)
      expect(response).to be_successful
    end

    it "shows the described other sector under the sectors" do
      report.update!(other_sector_description: "Foster youth")
      get workshop_monthly_report_url(report)
      expect(response.body).to include("Foster youth")
    end

    it "renders sections for associated data" do
      get workshop_monthly_report_url(report)
      expect(response.body).to include("Author credit")
      expect(response.body).to include("Organization")
      expect(response.body).to include("Workshop")
      expect(response.body).to include("Uploads")
    end
  end

  describe "removed REST actions" do
    it "does not expose new_workshop_monthly_report_path" do
      expect(Rails.application.routes.url_helpers).not_to respond_to(:new_workshop_monthly_report_path)
    end

    it "does not expose edit_workshop_monthly_report_path" do
      expect(Rails.application.routes.url_helpers).not_to respond_to(:edit_workshop_monthly_report_path)
    end

    it "does not route POST /workshop_monthly_reports" do
      expect { Rails.application.routes.recognize_path("/workshop_monthly_reports", method: :post) }
        .to raise_error(ActionController::RoutingError)
    end

    it "does not route PATCH /workshop_monthly_reports/:id" do
      expect { Rails.application.routes.recognize_path("/workshop_monthly_reports/1", method: :patch) }
        .to raise_error(ActionController::RoutingError)
    end

    it "does not route DELETE /workshop_monthly_reports/:id" do
      expect { Rails.application.routes.recognize_path("/workshop_monthly_reports/1", method: :delete) }
        .to raise_error(ActionController::RoutingError)
    end
  end

  describe "old monthly report URLs" do
    it "redirects the list, keeping its filters" do
      get "/monthly_reports?year=2026"
      expect(response).to redirect_to("/workshop_monthly_reports?year=2026")
    end

    it "redirects a report's page" do
      get "/monthly_reports/42"
      expect(response).to redirect_to("/workshop_monthly_reports/42")
    end
  end
end
