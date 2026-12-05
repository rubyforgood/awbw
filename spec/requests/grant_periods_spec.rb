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
    end

    it "filters by funds remaining" do
      spent = grant.grant_periods.first
      create(:scholarship, grant_period: spent, amount_cents: spent.amount_cents)

      get grant_periods_url(funds: "available"), headers: frame
      expect(response.body).to include("No grant periods match")

      get grant_periods_url(funds: "none"), headers: frame
      expect(response.body).to include("1 grant period")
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

  describe "POST /grants/:grant_id/grant_periods" do
    it "adds a period to the grant" do
      expect {
        post grant_grant_periods_url(grant), params: { grant_period: { amount_dollars: "7500", funds_received_on: "2027-01-05", tasks: "New task" } }
      }.to change { grant.grant_periods.count }.by(1)

      period = grant.grant_periods.reload.first
      expect(period).to have_attributes(amount_cents: 750_000, year: 2027, tasks: "New task", created_by: admin)
      expect(response).to redirect_to(grant_url(grant))
    end

    it "re-renders when the period ends before it starts" do
      post grant_grant_periods_url(grant), params: { grant_period: { amount_dollars: "100", starts_on: "2027-07-01", ends_on: "2027-06-01" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("must be on or after the start date")
    end
  end

  describe "PATCH /grant_periods/:id" do
    it "returns to the periods list when edited from it" do
      period = grant.grant_periods.first
      patch grant_period_url(period, return_to: "grant_periods"), params: { grant_period: { amount_dollars: "900" } }

      expect(response).to redirect_to(grant_periods_path(grant_id: grant.id))
    end

    it "updates the period" do
      period = grant.grant_periods.first
      patch grant_period_url(period), params: { grant_period: { amount_dollars: "900" } }

      expect(period.reload.amount_cents).to eq(90_000)
      expect(response).to redirect_to(grant_url(grant))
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
