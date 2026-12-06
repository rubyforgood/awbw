require "rails_helper"

RSpec.describe Allocation, type: :model do
  describe "validations" do
    describe "validate_ce_registration_cost" do
      let(:ce_reg) { create(:continuing_education_registration, cost_cents: 10_000) }
      let(:payment) { create(:payment, amount_cents: 10_000, amount_cents_remaining: 10_000) }

      it "is valid when amount is within the CE cost" do
        allocation = build(:allocation, source: payment, allocatable: ce_reg, amount: 5_000)
        expect(allocation).to be_valid
      end

      it "is invalid when allocating more than the remaining CE cost" do
        create(:allocation, source: payment, allocatable: ce_reg, amount: 8_000)
        second_payment = create(:payment, amount_cents: 5_000, amount_cents_remaining: 5_000)
        allocation = build(:allocation, source: second_payment, allocatable: ce_reg, amount: 5_000)
        expect(allocation).not_to be_valid
        expect(allocation.errors[:base].join).to include("Cannot allocate more than remaining CE cost")
      end

      it "is invalid when the CE registration is already fully paid" do
        create(:allocation, source: payment, allocatable: ce_reg, amount: 10_000)
        second_payment = create(:payment, amount_cents: 5_000, amount_cents_remaining: 5_000)
        allocation = build(:allocation, source: second_payment, allocatable: ce_reg, amount: 1_000)
        expect(allocation).not_to be_valid
        expect(allocation.errors[:base]).to include("CE registration is already fully paid.")
      end
    end

    describe "membership invoices" do
      let(:term) { create(:membership_invoice, cost_cents: 2_500) }
      let(:payment) { create(:payment, amount_cents: 2_500, amount_cents_remaining: 2_500) }

      it "is valid when amount is within the membership cost" do
        expect(build(:allocation, source: payment, allocatable: term, amount: 1_000)).to be_valid
      end

      it "is invalid when allocating more than the remaining membership balance" do
        create(:allocation, source: payment, allocatable: term, amount: 2_000)
        allocation = build(:allocation,
          source: create(:payment, amount_cents: 2_000, amount_cents_remaining: 2_000),
          allocatable: term, amount: 2_000)

        expect(allocation).not_to be_valid
        expect(allocation.errors[:base].join).to include("Cannot allocate more than the remaining membership balance")
      end

      it "is invalid when the invoice is already fully paid" do
        create(:allocation, source: payment, allocatable: term, amount: 2_500)
        allocation = build(:allocation,
          source: create(:payment, amount_cents: 500, amount_cents_remaining: 500),
          allocatable: term, amount: 500)

        expect(allocation).not_to be_valid
        expect(allocation.errors[:base]).to include("Membership invoice is already fully paid.")
      end

      it "is invalid when the invoice is comped" do
        allocation = build(:allocation, source: payment, allocatable: create(:membership_invoice, :comped), amount: 500)

        expect(allocation).not_to be_valid
        expect(allocation.errors[:base]).to include("Cannot allocate to a membership invoice with no cost.")
      end

      it "allows a reversal on a fully paid invoice" do
        create(:allocation, source: payment, allocatable: term, amount: 2_500)
        expect(build(:allocation, source: payment, allocatable: term, amount: -2_500)).to be_valid
      end

      it "clears a stale checkout lock when a payment is applied" do
        term.update_columns(payment_in_progress_at: 32.minutes.ago, checkout_session_id: "cs_test_123")

        create(:allocation, source: payment, allocatable: term, amount: 1_000)

        expect(term.reload.payment_in_progress_at).to be_nil
        expect(term.checkout_session_id).to be_nil
      end

      it "blocks a manual payment while an online checkout is in progress" do
        term.update_columns(payment_in_progress_at: Time.current, checkout_session_id: "cs_test_123")

        allocation = build(:allocation, source: payment, allocatable: term, amount: 1_000)

        expect(allocation).not_to be_valid
        expect(allocation.errors[:base].join).to include("A payment is already in progress")
      end

      it "allows an external processor payment while an online checkout is in progress" do
        term.update_columns(payment_in_progress_at: Time.current, checkout_session_id: "cs_test_123")
        external_payment = create(:external_processor_payment,
          person: term.person, amount_cents: 1_000, amount_cents_remaining: 1_000)

        allocation = build(:allocation, source: external_payment, allocatable: term, amount: 1_000)

        expect(allocation).to be_valid
      end
    end

    describe "validate_event_registration_cost" do
      let(:event) { create(:event, cost_cents: 10_000) }
      let(:registration) { create(:event_registration, event:) }
      let(:payment) { create(:payment, amount_cents: 10_000, amount_cents_remaining: 10_000) }

      it "is valid when amount is within remaining cost" do
        allocation = build(:allocation, source: payment, allocatable: registration, amount: 5_000)
        expect(allocation).to be_valid
      end

      it "is valid when amount exactly covers remaining cost" do
        allocation = build(:allocation, source: payment, allocatable: registration, amount: 10_000)
        expect(allocation).to be_valid
      end

      it "is invalid when allocating to a zero-cost event" do
        free_reg = create(:event_registration, event: create(:event, cost_cents: 0))
        allocation = build(:allocation, source: payment, allocatable: free_reg, amount: 5_000)
        expect(allocation).not_to be_valid
        expect(allocation.errors[:base]).to include("Cannot allocate to a free event.")
      end

      it "is invalid when allocating to a free event" do
        free_event = create(:event, cost_cents: nil)
        free_reg = create(:event_registration, event: free_event)
        allocation = build(:allocation, source: payment, allocatable: free_reg, amount: 5_000)
        expect(allocation).not_to be_valid
        expect(allocation.errors[:base]).to include("Cannot allocate to a free event.")
      end

      it "is invalid when a positive amount is allocated to a fully paid registration" do
        create(:allocation, source: payment, allocatable: registration, amount: 10_000)
        second_payment = create(:payment, amount_cents: 5_000, amount_cents_remaining: 5_000)
        allocation = build(:allocation, source: second_payment, allocatable: registration, amount: 1_000)
        expect(allocation).not_to be_valid
        expect(allocation.errors[:base]).to include("Event registration is already fully paid.")
      end

      it "allows a reversal (negative amount) on a fully paid registration" do
        create(:allocation, source: payment, allocatable: registration, amount: 10_000)
        allocation = build(:allocation, source: payment, allocatable: registration, amount: -10_000)
        expect(allocation).to be_valid
      end

      it "allows a zero allocation on a fully paid registration" do
        create(:allocation, source: payment, allocatable: registration, amount: 10_000)
        allocation = build(:allocation, source: payment, allocatable: registration, amount: 0)
        expect(allocation).to be_valid
      end

      it "is invalid when amount exceeds remaining cost" do
        create(:allocation, source: payment, allocatable: registration, amount: 8_000)
        second_payment = create(:payment, amount_cents: 5_000, amount_cents_remaining: 5_000)
        allocation = build(:allocation, source: second_payment, allocatable: registration, amount: 5_000)
        expect(allocation).not_to be_valid
        expect(allocation.errors[:base]).to include(a_string_starting_with("Cannot allocate more than remaining"))
      end

      it "allows increasing an existing allocation when there is room" do
        allocation = create(:allocation, source: payment, allocatable: registration, amount: 3_000)
        allocation.amount = 7_000
        expect(allocation).to be_valid
      end

      it "blocks increasing an existing allocation beyond the event cost" do
        allocation = create(:allocation, source: payment, allocatable: registration, amount: 3_000)
        allocation.amount = 15_000
        expect(allocation).not_to be_valid
        expect(allocation.errors[:base]).to include(a_string_starting_with("Cannot allocate more than remaining"))
      end

      context "on a registration transferred out to another" do
        let(:transferred_out) { create(:event_registration, event:, status: "transferred_out") }
        let!(:destination) do
          create(:event_registration, event: create(:event, cost_cents: 10_000), transferred_from_registration: transferred_out)
        end

        def pay(registration, amount)
          create(:allocation, allocatable: registration, amount:,
            source: create(:payment, amount_cents: amount, amount_cents_remaining: amount))
        end

        it "rejects a scholarship the destination's payments already cover" do
          pay(destination, 10_000)
          scholarship = create(:scholarship, recipient: transferred_out.registrant, amount_cents: 10_000)
          allocation = build(:allocation, source: scholarship, allocatable: transferred_out, amount: 10_000)
          expect(allocation).not_to be_valid
          expect(allocation.errors[:base]).to include("Event registration is already fully paid.")
        end

        it "caps it at what the shared balance still owes" do
          pay(destination, 6_000)
          allocation = build(:allocation, source: payment, allocatable: transferred_out, amount: 5_000)
          expect(allocation).not_to be_valid
          expect(allocation.errors[:base]).to include("Cannot allocate more than remaining event cost. Remaining: $40")
        end

        it "allows it within the shared balance" do
          pay(destination, 6_000)
          allocation = build(:allocation, source: payment, allocatable: transferred_out, amount: 4_000)
          expect(allocation).to be_valid
        end

        it "blocks raising an existing allocation past the shared balance" do
          allocation = pay(transferred_out, 3_000)
          pay(destination, 5_000)
          allocation.amount = 6_000
          expect(allocation).not_to be_valid
          expect(allocation.errors[:base]).to include("Cannot allocate more than remaining event cost. Remaining: $50")
        end

        it "still lets an over-allocated one shrink" do
          allocation = pay(transferred_out, 10_000)
          build(:allocation, source: payment, allocatable: destination, amount: 10_000).save!(validate: false)
          allocation.amount = 8_000
          expect(allocation).to be_valid
        end

        it "checks against the last registration of a chained transfer" do
          destination.update!(status: "transferred_out")
          last = create(:event_registration, event: create(:event, cost_cents: 10_000), transferred_from_registration: destination)
          pay(last, 10_000)
          allocation = build(:allocation, source: payment, allocatable: transferred_out, amount: 1_000)
          expect(allocation).not_to be_valid
          expect(allocation.errors[:base]).to include("Event registration is already fully paid.")
        end
      end

      it "does not run the event-cost validation for a non-EventRegistration allocatable" do
        ce_reg = create(:continuing_education_registration, cost_cents: 10_000)
        allocation = build(:allocation, source: payment, allocatable: ce_reg, amount: 5_000)
        expect(allocation).to be_valid
        expect(allocation.errors[:base]).to be_empty
      end
    end
  end

  describe "logging an allocation made with no one signed in" do
    let(:payer) { create(:user, :with_person).person }
    let(:registration) { create(:event_registration, event: create(:event, cost_cents: 15_000)) }
    let(:card_payment) do
      ExternalProcessorPayment.new(person: payer, amount_cents: 15_000, amount_cents_remaining: 15_000,
        currency: "usd", stripe_charge_id: "ch_unattended").tap { |payment| payment.skip_pay_charge_validation = true }
    end

    def logged(allocation)
      Ahoy::Event.find_by(name: "create.allocation", resource_type: "Allocation", resource_id: allocation.id)
    end

    it "credits a card payment's allocation to the payer, from Stripe" do
      card_payment.save!
      allocation = create(:allocation, source: card_payment, allocatable: registration, amount: 15_000)

      event = logged(allocation)
      expect(event.user).to eq(payer.user)
      expect(event.properties).to include("source" => Allocation::STRIPE_SOURCE)
      expect(event.properties["attributes"]).to include("amount" => 15_000, "allocatable_id" => registration.id)
    end

    it "shows on the registration's change log" do
      card_payment.save!
      allocation = create(:allocation, source: card_payment, allocatable: registration, amount: 15_000)

      expect(Analytics::RegistrationActivityEvents.new(registration).change_log.mutations).to include(logged(allocation))
    end

    it "credits a discount code used while logged out to the registrant" do
      registration.update!(registrant: payer)
      discount = create(:discount, amount_cents: 5_000, event: registration.event)
      allocation = create(:allocation, source: discount, allocatable: registration, amount: 5_000)

      event = logged(allocation)
      expect(event.user).to eq(payer.user)
      expect(event.properties).to include("source" => Allocation::DISCOUNT_CODE_SOURCE)
    end

    it "logs other sources as made by the system, with no user when the payer has no account" do
      payment = create(:payment, amount_cents: 15_000, amount_cents_remaining: 15_000)
      allocation = create(:allocation, source: payment, allocatable: registration, amount: 15_000)

      event = logged(allocation)
      expect(event.user).to be_nil
      expect(event.properties).to include("source" => Allocation::SYSTEM_SOURCE)
    end

    it "logs once, by the regular tracker, when the signed-in context ends before the commit" do
      card_payment.save!
      allocation = nil
      ActiveRecord::Base.transaction do
        Current.set(user: create(:user)) do
          allocation = create(:allocation, source: card_payment, allocatable: registration, amount: 15_000)
        end
      end

      expect(logged(allocation)).to be_nil
      expect(Analytics::LifecycleBuffer.store.count { |payload| payload[:name] == "create.allocation" }).to eq(1)
    ensure
      Analytics::LifecycleBuffer.store.clear
    end

    it "leaves the log to the request when someone is signed in" do
      card_payment.save!
      Current.set(user: create(:user)) do
        allocation = create(:allocation, source: card_payment, allocatable: registration, amount: 15_000)

        expect(logged(allocation)).to be_nil
      end
    ensure
      Analytics::LifecycleBuffer.store.clear
    end
  end
end
