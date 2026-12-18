require "rails_helper"

RSpec.describe "Allocations", type: :request do
  let(:admin)     { create(:user, :admin) }
  let(:event)     { create(:event, cost_cents: 10_000) }
  let(:reg)       { create(:event_registration, event:) }

  before { sign_in admin }

  describe "GET /allocations/new" do
    let(:submission) { create(:form_submission, event: event, role: "bulk_payment") }
    let(:payment)    { create(:payment, form_submission: submission, amount_cents: 5000, amount_cents_remaining: 5000) }

    it "posts the allocation back with the return context so the eyebrow survives the round trip" do
      get new_allocation_path(source_sgid: payment.to_sgid.to_s, return_to: "bulk_payments", expand: submission.id)

      expect(response.body).to include("action=\"/allocations?expand=#{submission.id}&amp;return_to=bulk_payments\"")
      expect(response.body).to match(%r{/payments/#{payment.id}\?expand=#{submission.id}&amp;return_to=bulk_payments})
    end

    it "offers CE registrations in the allocatable picker" do
      get new_allocation_path(source_sgid: payment.to_sgid.to_s)

      expect(response.body).to include("CE registration")
      expect(response.body).to include("data-remote-select-model-value=\"continuing_education_registration\"")
    end
  end

  describe "GET /allocations scoped to a membership invoice" do
    let(:term) { create(:membership_invoice, cost_cents: 2_500) }

    it "offers cash, cheque and discount for a membership invoice" do
      get allocations_path(allocatable_sgid: term.to_sgid.to_s)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Add cash payment", "Add check payment", "Add discount")
      expect(response.body).to include(term.registrant.full_name)
    end

    it "lists an allocation already recorded against the year" do
      create(:allocation, source: create(:payment, amount_cents: 2_500), allocatable: term, amount: 2_500)

      get allocations_path(allocatable_sgid: term.to_sgid.to_s)

      expect(response.body).not_to include("No payments or allocations recorded yet")
    end

    it "links a membership allocation somewhere followable from the global list" do
      create(:allocation, source: create(:payment, amount_cents: 2_500), allocatable: term, amount: 2_500)

      get allocations_path, headers: { "Turbo-Frame" => "allocations_results" }
      expect(response.body).to include("href=\"#{membership_invoice_path(term)}\"")

      get membership_invoice_path(term)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(term.decorate.period_range)
    end
  end

  describe "GET /allocations" do
    it "renders the searchable list of all allocations" do
      get allocations_path

      expect(response).to have_http_status(:success)
      expect(response.body).to include("All allocations")
    end

    it "offers CE registrations in the allocated-to filter" do
      get allocations_path

      expect(response.body).to include("value=\"ContinuingEducationRegistration\"")
      expect(response.body).to include("data-remote-select-model-value=\"continuing_education_registration\"")
    end

    it "filters allocations by CE registration" do
      ce = create(:continuing_education_registration, cost_cents: 5_000)
      create(:allocation, source: create(:payment, amount_cents: 2_500), allocatable: ce, amount: 2_500)
      create(:allocation, source: create(:payment, amount_cents: 2_500), allocatable: reg, amount: 2_500)

      get allocations_path(allocatable_type: "ContinuingEducationRegistration", allocatable_id: ce.id),
          headers: { "Turbo-Frame" => "allocations_results" }

      expect(response).to have_http_status(:success)
      expect(response.body).to include("1 allocation")
    end

    it "renders the focused view scoped to a single registration" do
      get allocations_path(allocatable_sgid: reg.to_sgid.to_s)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Allocations")
      expect(response.body).to include("Add cash payment")
      expect(response.body).to include(reg.registrant.full_name)
    end

    it "renders the focused view scoped to a CE registration" do
      ce = create(:continuing_education_registration, cost_cents: 5_000)

      get allocations_path(allocatable_sgid: ce.to_sgid.to_s)

      expect(response).to have_http_status(:success)
      expect(response.body).to include("Add cash payment", "Add check payment", "Add discount")
      expect(response.body).to include(ce.registrant.full_name)
    end

    it "warns with a caution banner when the registration was transferred out (#1944)" do
      reg.update!(status: "transferred_out")

      get allocations_path(allocatable_sgid: reg.to_sgid.to_s)

      expect(response.body).to include("transferred-out registration")
    end

    it "does not warn for an active registration" do
      get allocations_path(allocatable_sgid: reg.to_sgid.to_s)

      expect(response.body).not_to include("transferred-out registration")
    end

    it "shows who created and last updated each allocation on hover" do
      creator = create(:user, :admin, :with_person)
      editor = create(:user, :admin, :with_person)
      allocation = create(:allocation, source: create(:payment, amount_cents: 2_500), allocatable: reg,
                                       amount: 2_500, created_by: creator, updated_by: creator)
      allocation.update_columns(updated_by_id: editor.id, updated_at: 1.hour.from_now)

      get allocations_path(allocatable_sgid: reg.to_sgid.to_s)

      expect(response.body).to include("by #{creator.person.full_name}")
      expect(response.body).to include("Updated ")
      expect(response.body).to include("by #{editor.person.full_name}")
    end

    it "renders the results turbo frame" do
      get allocations_path, headers: { "Turbo-Frame" => "allocations_results" }

      expect(response).to have_http_status(:success)
    end

    it "links the back link to the registrants roster (anchored to the row) when return_to=registrants" do
      get allocations_path(allocatable_sgid: reg.to_sgid.to_s, return_to: "registrants")

      expect(response.body).to include("href=\"#{registrants_event_path(event, highlight: reg.id, anchor: "registrant-row-#{reg.id}")}\"")
    end

    it "links the back link to bulk payments, re-expanding the submission row, when return_to=bulk_payments" do
      get allocations_path(allocatable_sgid: reg.to_sgid.to_s, return_to: "bulk_payments", expand: "42")

      expect(response.body).to include("href=\"#{bulk_payments_event_path(event, expand: "42", anchor: "payment-card-42")}\"")
    end

    it "links the back link to the registration by default" do
      get allocations_path(allocatable_sgid: reg.to_sgid.to_s)

      expect(response.body).to include("href=\"#{edit_event_registration_path(reg)}\"")
    end
  end

  describe "POST /allocations" do
    context "with a Scholarship source" do
      let(:scholarship) { create(:scholarship) }

      it "creates an allocation and redirects to scholarship" do
        expect {
          post allocations_path, params: {
            allocation: {
              source_type: "Scholarship",
              source_id: scholarship.id,
              allocatable_type: "EventRegistration",
              allocatable_id: reg.id,
              amount_dollars: "10.00"
            }
          }
        }.to change(Allocation, :count).by(1)

        expect(response).to redirect_to(scholarship_path(scholarship))
        expect(Allocation.last.source).to eq(scholarship)
        expect(Allocation.last.amount).to eq(1000)
      end
    end

    context "with a Refund source" do
      let(:payment) { create(:payment, amount_cents: 5000, amount_cents_remaining: 5000) }
      let(:refund)  { create(:refund, refundable: payment, recipient: create(:person), amount_cents: 1000, method: "check") }

      it "creates an allocation and redirects to refund" do
        expect {
          post allocations_path, params: {
            allocation: {
              source_type: "Refund",
              source_id: refund.id,
              allocatable_type: "EventRegistration",
              allocatable_id: reg.id,
              amount_dollars: "5.00"
            }
          }
        }.to change(Allocation, :count).by(1)

        expect(response).to redirect_to(refund_path(refund))
        expect(Allocation.last.source).to eq(refund)
      end
    end

    context "with a Discount source" do
      let(:discount) { create(:discount) }

      it "creates an allocation and redirects to discount" do
        expect {
          post allocations_path, params: {
            allocation: {
              source_type: "Discount",
              source_id: discount.id,
              allocatable_type: "EventRegistration",
              allocatable_id: reg.id,
              amount_dollars: "10.00"
            }
          }
        }.to change(Allocation, :count).by(1)

        expect(response).to redirect_to(discount_path(discount))
        expect(Allocation.last.source).to eq(discount)
      end
    end

    context "with a ContinuingEducationRegistration allocatable" do
      let(:scholarship) { create(:scholarship) }
      let(:ce) { create(:continuing_education_registration, cost_cents: 5_000) }

      it "creates an allocation and redirects to scholarship" do
        expect {
          post allocations_path, params: {
            allocation: {
              source_type: "Scholarship",
              source_id: scholarship.id,
              allocatable_type: "ContinuingEducationRegistration",
              allocatable_id: ce.id,
              amount_dollars: "10.00"
            }
          }
        }.to change(Allocation, :count).by(1)

        expect(response).to redirect_to(scholarship_path(scholarship))
        expect(Allocation.last.allocatable).to eq(ce)
        expect(Allocation.last.amount).to eq(1000)
      end
    end

    context "with an EventRegistration exceeding remaining cost" do
      let(:scholarship) { create(:scholarship) }

      before do
        create(:allocation, source: create(:payment, amount_cents: event.cost_cents, amount_cents_remaining: event.cost_cents), allocatable: reg, amount: 7_000)
      end

      it "does not create an allocation" do
        expect {
          post allocations_path, params: {
            allocation: {
              source_type: "Scholarship",
              source_id: scholarship.id,
              allocatable_type: "EventRegistration",
              allocatable_id: reg.id,
              amount_dollars: "35.00"
            }
          }
        }.not_to change(Allocation, :count)

        expect(response).to have_http_status(:unprocessable_content)
      end
    end
  end

  describe "POST /allocations/:id/revert" do
    context "with a Scholarship source" do
      let(:scholarship) { create(:scholarship) }
      let!(:allocation) { create(:allocation, source: scholarship, allocatable: reg, amount: 1000) }

      it "reverts the allocation and redirects to scholarship" do
        expect {
          post revert_allocation_path(allocation)
        }.to change(Allocation, :count).by(1)

        expect(response).to redirect_to(scholarship_path(scholarship))
        expect(allocation.reload.reverted?).to be true
        expect(Allocation.last.amount).to eq(-1000)
      end
    end

    context "with a Refund source" do
      let(:payment)   { create(:payment, amount_cents: 5000, amount_cents_remaining: 5000) }
      let(:refund)    { create(:refund, refundable: payment, recipient: create(:person), amount_cents: 1000, method: "check") }
      let!(:allocation) { create(:allocation, source: refund, allocatable: reg, amount: 500) }

      it "reverts the allocation and redirects to refund" do
        expect {
          post revert_allocation_path(allocation)
        }.to change(Allocation, :count).by(1)

        expect(response).to redirect_to(refund_path(refund))
        expect(allocation.reload.reverted?).to be true
      end
    end

    context "with a Discount source" do
      let(:discount)   { create(:discount) }
      let!(:allocation) { create(:allocation, source: discount, allocatable: reg, amount: 1000) }

      it "reverts the allocation and redirects to discount" do
        expect {
          post revert_allocation_path(allocation)
        }.to change(Allocation, :count).by(1)

        expect(response).to redirect_to(discount_path(discount))
        expect(allocation.reload.reverted?).to be true
      end
    end

    context "reverting a bulk-payment allocation" do
      let(:submission) { create(:form_submission, event: event, role: "bulk_payment") }
      let(:payment)    { create(:payment, form_submission: submission, amount_cents: 5000, amount_cents_remaining: 4000) }
      let!(:allocation) { create(:allocation, source: payment, allocatable: reg, amount: 1000) }

      it "carries the return context onto the payment page so its eyebrow goes back to the card" do
        post revert_allocation_path(allocation, return_to: "bulk_payments", expand: submission.id)

        expect(response).to redirect_to(payment_path(payment, return_to: "bulk_payments", expand: submission.id))
      end
    end
  end
end
