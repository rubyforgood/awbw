require "rails_helper"

RSpec.describe "/grant_periods", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:grant) do
    create(:grant, name: "Annual Fund", tasks: "Send a report", funds_received_on: Date.new(2026, 1, 10),
                   funds_allocation_deadline: Date.new(2026, 12, 31))
  end

  before { sign_in admin }

  describe "GET /grants/:grant_id/grant_periods/new" do
    it "prefills the next period a year on, with the grant's terms" do
      get new_grant_grant_period_url(grant)

      expect(response).to be_successful
      expect(response.body).to include("Add a grant period", 'value="2027-12-31"', "Send a report")
      expect(response.body).to include(%(action="#{grant_grant_periods_path(grant)}"))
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
