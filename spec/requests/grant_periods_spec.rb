require "rails_helper"

RSpec.describe "/grant_periods", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:grant) do
    create(:grant, name: "Annual Fund", tasks: "Send a report", funds_received_on: Date.new(2026, 1, 10),
                   funds_allocation_deadline: Date.new(2026, 12, 31))
  end

  before { sign_in admin }

  describe "GET /grant_periods" do
    let(:frame) { { "Turbo-Frame" => "grant_periods_results" } }

    it "renders the filters and an empty results frame, linking back to the grant edit" do
      get grant_periods_url(grant_id: grant.id, return_to: "grant_edit")

      expect(response).to be_successful
      expect(response.body).to include("Grant periods", 'id="grant_periods_results"', edit_grant_path(grant))
    end

    it "lists one grant's periods, including one with no dates" do
      create(:grant_period, grant:, funds_received_on: nil, funds_allocation_deadline: nil)
      other = create(:grant, name: "Other Fund")

      get grant_periods_url(grant_id: grant.id), headers: frame

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("grant_periods_results", "2026", "No dates", "2 grant periods")
      expect(response.body).not_to include(other.name)
      expect(response.body).to include(edit_grant_period_path(grant.grant_periods.first, return_to: "grant_periods"))
      expect(response.body).not_to include(">Edit<")
    end

    it "links a period's scholarship count to that period on the grant page" do
      create(:scholarship, grant:)

      get grant_periods_url(grant_id: grant.id), headers: frame

      period = grant.grant_periods.first
      expect(response.body).to include(grant_path(grant, return_to: "grant_periods", anchor: ActionView::RecordIdentifier.dom_id(period)))
    end

    it "filters by funder" do
      other = create(:grant, name: "Other Fund", funder: create(:person))

      get grant_periods_url(funder_sgid: other.funder.to_signed_global_id.to_s), headers: frame

      expect(response.body).to include("Other Fund", "1 grant period")
      expect(response.body).not_to include("Annual Fund")
    end

    it "filters to periods that overlap a date range" do
      create(:grant_period, grant:, starts_on: Date.new(2024, 7, 1), ends_on: Date.new(2025, 6, 30))

      get grant_periods_url(from: "2025-01-01", to: "2025-03-31"), headers: frame
      expect(response.body).to include("2024-25", "1 grant period")

      get grant_periods_url(from: "2026-02-01"), headers: frame
      expect(response.body).to include("1 grant period")
      expect(response.body).not_to include("2024-25")
    end

    it "shows what's left as a chip" do
      grant
      get grant_periods_url, headers: frame
      expect(response.body).to include("$5,000.00 left")
    end

    it "filters by funds remaining" do
      spent = grant.grant_periods.first
      create(:scholarship, grant_period: spent, amount_cents: spent.amount_cents)

      get grant_periods_url(funds: "available"), headers: frame
      expect(response.body).to include("No grant periods match")

      get grant_periods_url(funds: "none"), headers: frame
      expect(response.body).to include("1 grant period")
    end

    it "sorts undated periods to the top or bottom across every page" do
      grant
      12.times { |i| create(:grant_period, grant:, funds_received_on: Date.new(2020, 1, 1) + i.days) }
      create(:grant_period, grant:, funds_received_on: nil, amount_cents: 123_456)

      get grant_periods_url(sort: "received", direction: "asc"), headers: frame
      expect(response.body).to include("$1,234.56", "Jan 1, 2020")
      expect(response.body).not_to include("Jan 10, 2026")

      get grant_periods_url(sort: "received", direction: "desc"), headers: frame
      expect(response.body).to include("Jan 10, 2026")
      expect(response.body).not_to include("$1,234.56", "Jan 1, 2020")
    end

    it "sorts by every column header" do
      create(:scholarship, grant:)

      GrantPeriodsController::SORTS.each_key do |sort|
        get grant_periods_url(sort:, direction: "asc"), headers: frame
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Annual Fund", CGI.escapeHTML(grant_periods_path(sort:, direction: "desc")))
      end
    end

    it "is admin-only" do
      sign_in create(:user)
      get grant_periods_url
      expect(response).to redirect_to(root_path)
    end
  end

  describe "GET /grants/:grant_id/grant_periods/new" do
    it "prefills the next period a year on, with the grant's terms" do
      get new_grant_grant_period_url(grant)

      expect(response).to be_successful
      expect(response.body).to include("Add a grant period: Annual Fund", 'value="2027-12-31"', "Send a report")
      expect(response.body).to include(%(action="#{grant_grant_periods_path(grant)}"))
      expect(response.body).to match(/required="required"[^>]*name="grant_period\[starts_on\]"|name="grant_period\[starts_on\]"[^>]*required="required"/)
      expect(response.body).to match(/required="required"[^>]*name="grant_period\[ends_on\]"|name="grant_period\[ends_on\]"[^>]*required="required"/)
      expect(response.body).to match(/required="required"[^>]*name="grant_period\[funds_allocation_deadline\]"|name="grant_period\[funds_allocation_deadline\]"[^>]*required="required"/)
    end

    it "is admin-only" do
      sign_in create(:user)
      get new_grant_grant_period_url(grant)
      expect(response).to redirect_to(root_path)
    end
  end

  describe "GET /grant_periods/new" do
    it "shows an empty period form with a grant picker" do
      grant
      get new_grant_period_url(return_to: "grant_periods")

      expect(response).to be_successful
      expect(response.body).to include("Add a grant period", 'name="grant_period[grant_id]"', "Annual Fund")
      expect(response.body).to include(%(action="#{grant_periods_path(return_to: "grant_periods")}"))
      expect(response.body).not_to include('value="2027-12-31"', "Send a report")
    end

    it "is admin-only" do
      sign_in create(:user)
      get new_grant_period_url
      expect(response).to redirect_to(root_path)
    end
  end

  describe "POST /grant_periods" do
    it "adds a period to the picked grant, copying its terms, and returns to the list" do
      expect {
        post grant_periods_url(return_to: "grant_periods"), params: { grant_period: { grant_id: grant.id, amount_dollars: "100", starts_on: "2027-01-01", ends_on: "2027-12-31", funds_allocation_deadline: "2027-11-30" } }
      }.to change { grant.grant_periods.count }.by(1)

      expect(response).to redirect_to(grant_periods_path(grant_id: grant.id))
      expect(grant.grant_periods.reload.first.tasks).to eq("Send a report")
    end

    it "re-renders the form when no grant is picked" do
      grant
      post grant_periods_url(return_to: "grant_periods"), params: { grant_period: { grant_id: "", amount_dollars: "100", starts_on: "2027-01-01", ends_on: "2027-12-31", funds_allocation_deadline: "2027-11-30" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('name="grant_period[grant_id]"', "Grant must exist")
    end
  end

  describe "POST /grants/:grant_id/grant_periods" do
    it "adds a period to the grant" do
      expect {
        post grant_grant_periods_url(grant), params: { grant_period: { amount_dollars: "7500", funds_received_on: "2027-01-05", starts_on: "2027-01-01", ends_on: "2027-12-31", funds_allocation_deadline: "2027-11-30", tasks: "New task" } }
      }.to change { grant.grant_periods.count }.by(1)

      period = grant.grant_periods.reload.first
      expect(period).to have_attributes(amount_cents: 750_000, year: 2027, tasks: "New task", created_by: admin)
      expect(response).to redirect_to(grant_url(grant))
    end

    it "re-renders when a required date is missing" do
      grant
      expect {
        post grant_grant_periods_url(grant), params: { grant_period: { amount_dollars: "100", starts_on: "2027-01-01" } }
      }.not_to change(GrantPeriod, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Period ends can&#39;t be blank", "Funds allocation deadline can&#39;t be blank")
    end

    it "re-renders when the period ends before it starts" do
      post grant_grant_periods_url(grant), params: { grant_period: { amount_dollars: "100", starts_on: "2027-07-01", ends_on: "2027-06-01", funds_allocation_deadline: "2027-06-01" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("must be on or after the start date")
    end
  end

  describe "POST /grants/:grant_id/grant_periods from the periods list" do
    it "returns to the periods list filtered to the grant" do
      post grant_grant_periods_url(grant, return_to: "grant_periods"), params: { grant_period: { amount_dollars: "100", starts_on: "2027-01-01", ends_on: "2027-12-31", funds_allocation_deadline: "2027-11-30" } }

      expect(response).to redirect_to(grant_periods_path(grant_id: grant.id))
    end
  end

  describe "PATCH /grant_periods/:id" do
    it "returns to the periods list when edited from it" do
      period = grant.grant_periods.first
      patch grant_period_url(period, return_to: "grant_periods"), params: { grant_period: { amount_dollars: "900", starts_on: "2026-01-01", ends_on: "2026-12-31" } }

      expect(response).to redirect_to(grant_periods_path(grant_id: grant.id))
    end

    it "asks for the dates a period saved without them is missing" do
      period = grant.grant_periods.first
      patch grant_period_url(period), params: { grant_period: { amount_dollars: "900" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(period.reload.amount_cents).not_to eq(90_000)
    end

    it "updates the period" do
      period = grant.grant_periods.first
      patch grant_period_url(period), params: { grant_period: { amount_dollars: "900", starts_on: "2026-01-01", ends_on: "2026-12-31" } }

      expect(period.reload.amount_cents).to eq(90_000)
      expect(response).to redirect_to(grant_url(grant))
    end

    it "saves the period's FileMaker code" do
      period = grant.grant_periods.first
      patch grant_period_url(period), params: { grant_period: { filemaker_code: " F1581 ", starts_on: "2026-01-01", ends_on: "2026-12-31" } }

      expect(period.reload.filemaker_code).to eq("F1581")
    end
  end

  describe "comments and communications" do
    it "shows the comments and communications section on the edit page" do
      period = grant.grant_periods.first
      period.comments.create!(body: "Overage top-up from the funder")

      get edit_grant_period_url(period)

      expect(response.body).to include("Overage top-up from the funder")
    end

    it "saves a new comment on the period" do
      period = grant.grant_periods.first
      patch grant_period_url(period), params: { grant_period: { starts_on: "2026-01-01", ends_on: "2026-12-31",
                                                                comments_attributes: { "0" => { topic: "Note", body: "Year 3 of 3" } } } }

      expect(period.comments.sole).to have_attributes(body: "Year 3 of 3", created_by: admin)
    end
  end

  describe "DELETE /grant_periods/:id" do
    it "removes a period with no scholarships" do
      period = grant.grant_periods.first
      expect { delete grant_period_url(period) }.to change(GrantPeriod, :count).by(-1)
    end

    it "keeps a period with scholarships" do
      period = grant.grant_periods.first
      create(:scholarship, grant_period: period)

      expect { delete grant_period_url(period) }.not_to change(GrantPeriod, :count)
      expect(flash[:alert]).to include("has scholarships")
    end
  end
end
