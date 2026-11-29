# spec/models/concerns/pay_charge_extensions_spec.rb
require "rails_helper"

RSpec.describe PayChargeExtensions do
  let(:user) { create(:user) }
  let(:person) { create(:person, user: user) }
  let(:event) { create(:event, cost_cents: 15_00) }
  let(:registration) { create(:event_registration, registrant: person, event: event) }

  let(:pay_customer) do
    Pay::Customer.create!(owner: user, processor: :stripe, processor_id: "cus_test")
  end

  let(:charge_object) do
    {
      "id" => "ch_123",
      "object" => "charge",
      "amount" => 30_00,
      "currency" => "usd",
      "paid" => true,
      "metadata" => { "event_registration_id" => registration.id },
      "refunds" => { "object" => "list", "data" => [], "has_more" => false }
    }
  end

  let!(:pay_charge) do
    Pay::Charge.create!(
      customer: pay_customer,
      processor_id: "ch_123",
      amount: 30_00,
      amount_refunded: 0,
      currency: "usd",
      object: charge_object,
      metadata: { "event_registration_id" => registration.id }
    )
  end

  describe "charge creation" do
    context "when the charge is for a transferred-in registration" do
      let(:source) do
        create(:event_registration, event: create(:event, cost_cents: 50_00), registrant: person, status: "transferred_out")
      end
      let(:registration) do
        create(:event_registration, event: create(:event, cost_cents: 50_00), registrant: person,
          transferred_from_registration: source)
      end

      before do
        create(:allocation, allocatable: source, amount: 20_00,
          source: create(:payment, person: person, amount_cents: 20_00, amount_cents_remaining: 20_00))
      end

      it "clears the balance left after the source's payment" do
        expect(registration.allocations.sum(:amount)).to eq(30_00)
        expect(registration.reload).to be_paid_in_full
      end
    end

    it "creates an ExternalProcessorPayment" do
      payment = ExternalProcessorPayment.last
      expect(payment).to have_attributes(
        amount_cents: 30_00,
        person: person,
        pay_charge: pay_charge
      )
    end

    it "creates an Allocation for the remaining cost" do
      expect(Allocation.count).to eq(1)
      allocation = Allocation.last
      expect(allocation.source).to eq(ExternalProcessorPayment.last)
      expect(allocation.allocatable).to eq(registration)
      expect(allocation.amount).to eq(15_00)
    end

    it "adjusts amount_cents_remaining after allocation" do
      expect(ExternalProcessorPayment.last.amount_cents_remaining).to eq(15_00)
    end

    it "logs the allocation under the Stripe source, so the registration's change log shows it" do
      logged = Ahoy::Event.find_by(name: "create.allocation", resource_id: Allocation.last.id)

      expect(logged.properties["source"]).to eq(PayChargeExtensions::STRIPE_SOURCE)
    end

    it "leaves the log to the request when someone is signed in" do
      unpaid = create(:event_registration, registrant: person, event: create(:event, cost_cents: 15_00))
      Current.set(user: user) do
        expect {
          Pay::Charge.create!(customer: pay_customer, processor_id: "ch_signed_in", amount: 15_00, amount_refunded: 0,
            currency: "usd", object: charge_object.merge("id" => "ch_signed_in", "amount" => 15_00),
            metadata: { "event_registration_id" => unpaid.id })
        }.not_to change(Ahoy::Event, :count)
        expect(Analytics::LifecycleBuffer.store.map { |payload| payload[:name] }).to include("create.allocation")
      end
    ensure
      Analytics::LifecycleBuffer.store.clear
    end
  end

  describe "CE payment via ce_registration_id metadata" do
    let(:ce_registration) do
      create(:continuing_education_registration, event_registration: registration, cost_cents: 15_00)
    end

    let(:charge_object) do
      {
        "id" => "ch_ce_456",
        "object" => "charge",
        "amount" => 10_00,
        "currency" => "usd",
        "paid" => true,
        "metadata" => { "ce_registration_id" => ce_registration.id, "event_registration_id" => registration.id },
        "refunds" => { "object" => "list", "data" => [], "has_more" => false }
      }
    end

    let!(:pay_charge) do
      Pay::Charge.create!(
        customer: pay_customer,
        processor_id: "ch_ce_456",
        amount: 10_00,
        amount_refunded: 0,
        currency: "usd",
        object: charge_object,
        metadata: { "ce_registration_id" => ce_registration.id, "event_registration_id" => registration.id }
      )
    end

    it "creates an ExternalProcessorPayment" do
      payment = ExternalProcessorPayment.find_by(pay_charge_id: pay_charge.id)
      expect(payment).to have_attributes(
        amount_cents: 10_00,
        person: person,
        pay_charge: pay_charge
      )
    end

    it "creates an Allocation against the CE registration" do
      payment = ExternalProcessorPayment.find_by(pay_charge_id: pay_charge.id)
      allocation = payment.allocations.first
      expect(allocation.allocatable).to eq(ce_registration)
      expect(allocation.amount).to eq(10_00)
    end

    it "allocates against the CE registration even when event_registration_id is also present" do
      payment = ExternalProcessorPayment.find_by(pay_charge_id: pay_charge.id)
      expect(payment.allocations.first.allocatable).to eq(ce_registration)
      expect(Allocation.where(allocatable: registration, source: payment)).to be_empty
    end

    it "is idempotent" do
      expect do
        pay_charge.update!(object: charge_object)
      end.not_to change(ExternalProcessorPayment, :count)
    end
  end

  describe "refund sync" do
    let(:refunded_object) do
      charge_object.deep_merge(
        "amount_refunded" => 15_00,
        "refunds" => {
          "data" => [
            { "id" => "re_123", "object" => "refund", "amount" => 15_00, "currency" => "usd", "status" => "succeeded" }
          ]
        }
      )
    end

    let(:retrieved_charge) do
      instance_double(Stripe::Charge, to_hash: refunded_object)
    end

    before do
      allow(Stripe::Charge).to receive(:retrieve).and_return(retrieved_charge)
      pay_charge.update!(object: refunded_object, amount_refunded: 15_00)
    end

    it "creates a Refund record" do
      expect(Refund.count).to eq(1)
      refund = Refund.last
      expect(refund).to have_attributes(
        refundable: ExternalProcessorPayment.last,
        recipient: person,
        amount_cents: 15_00,
        method: "stripe",
        stripe_refund_id: "re_123"
      )
    end

    it "adjusts amount_cents_remaining correctly" do
      expect(ExternalProcessorPayment.last.amount_cents_remaining).to eq(0)
    end

    it "refreshes the stripe_charge metadata with the updated refund state" do
      payment = ExternalProcessorPayment.last
      expect(payment.metadata["stripe_charge"]).to include(
        "amount_refunded" => 15_00,
        "refunds" => hash_including("data" => array_including(hash_including("id" => "re_123")))
      )
    end

    it "is idempotent" do
      pay_charge.update!(object: refunded_object, amount_refunded: 15_00)
      expect(Refund.count).to eq(1)
    end
  end
  describe "membership invoice payments" do
    let(:member) { create(:person) }
    let(:membership) { create(:membership, person: member) }

    it "allocates a one-off balance payment to the invoice it names, not the charge date's" do
      target = create(:membership_invoice, membership: membership, cost_cents: 2_500,
        start_date: Date.current - 2.years, end_date: Date.current - 1.year - 1.day)
      current = create(:membership_invoice, membership: membership, cost_cents: 2_500,
        start_date: target.end_date + 1.day, end_date: target.end_date + Membership::INVOICE_PERIOD)

      Pay::Charge.create!(
        customer: pay_customer, processor_id: "ch_balance",
        amount: 2_500, amount_refunded: 0, currency: "usd",
        metadata: { "membership_id" => membership.id, "membership_invoice_id" => target.id },
        object: { "id" => "ch_balance", "amount" => 2_500, "currency" => "usd", "paid" => true,
                  "metadata" => {}, "refunds" => { "data" => [], "has_more" => false } }
      )

      expect(target.reload).to be_paid_in_full
      expect(current.reload).not_to be_paid_in_full
      expect(ExternalProcessorPayment.find_by(stripe_charge_id: "ch_balance").person).to eq(member)
    end
  end
end
