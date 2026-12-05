require "rails_helper"

RSpec.describe EventReceipt do
  describe ".from_registration" do
    let(:event) { create(:event, title: "AWBW 2-Day Art Facilitator Training", cost_cents: 150_000) }
    let(:registrant) { create(:person, first_name: "Helena", last_name: "Lopez") }
    let(:registration) { create(:event_registration, event: event, registrant: registrant) }

    it "reconciles the event charge against its payments to a zero balance" do
      payment = create(:payment, type: "CashPayment", amount_cents: 150_000)
      create(:allocation, source: payment, allocatable: registration, amount: 150_000)

      receipt = described_class.from_registration(registration)

      expect(receipt.attention).to eq("Helena Lopez")
      expect(receipt.bill_to_name).to eq("Helena Lopez")
      expect(receipt.total_cents).to eq(150_000)
      expect(receipt.amount_paid_cents).to eq(150_000)
      expect(receipt.balance_cents).to eq(0)
      expect(receipt).to be_paid_in_full

      item = receipt.line_items.first
      expect(item.description).to eq("AWBW 2-Day Art Facilitator Training")
      expect(item.amount_cents).to eq(150_000)

      entry = receipt.entries.first
      expect(receipt.entries.size).to eq(1)
      expect(entry.method).to eq("Cash")
      expect(entry.amount_cents).to eq(150_000)
    end

    it "labels a check payment with its check number" do
      payment = create(:payment, type: "CheckPayment", amount_cents: 150_000, check_number: "4821")
      create(:allocation, source: payment, allocatable: registration, amount: 150_000)

      receipt = described_class.from_registration(registration)
      entry = receipt.entries.first

      expect(entry.method).to eq("Check")
      expect(entry.reference).to eq("Check #4821")
    end

    it "lists multiple allocations as separate ledger entries in order" do
      cash = create(:payment, type: "CashPayment", amount_cents: 50_000)
      check = create(:payment, type: "CheckPayment", amount_cents: 100_000, check_number: "12")
      create(:allocation, source: cash, allocatable: registration, amount: 50_000)
      create(:allocation, source: check, allocatable: registration, amount: 100_000)

      receipt = described_class.from_registration(registration)

      expect(receipt.entries.map(&:method)).to eq([ "Cash", "Check" ])
      expect(receipt.entries.map(&:amount_cents)).to eq([ 50_000, 100_000 ])
      expect(receipt.amount_paid_cents).to eq(150_000)
      expect(receipt.balance_cents).to eq(0)
    end

    it "lists scholarship and discount credits as ledger entries and counts them toward amount paid" do
      payment = create(:payment, type: "CashPayment", amount_cents: 90_000)
      scholarship = create(:scholarship, recipient: registrant, amount_cents: 50_000)
      discount = create(:discount, amount_cents: 10_000)
      create(:allocation, source: payment, allocatable: registration, amount: 90_000)
      create(:allocation, source: scholarship, allocatable: registration, amount: 50_000)
      create(:allocation, source: discount, allocatable: registration, amount: 10_000)

      receipt = described_class.from_registration(registration)

      # Each allocation is its own ledger entry (so payments and credits are
      # distinguishable), while the summary's amount paid reconciles to the total.
      expect(receipt.entries.map(&:method)).to include("Cash", "Scholarship", "Discount")
      expect(receipt.amount_paid_cents).to eq(150_000)
      expect(receipt.balance_cents).to eq(0)
    end

    context "with a snapshotted organization" do
      let(:organization) { create(:organization, name: "Example Family Services") }

      before do
        create(:event_registration_organization, event_registration: registration, organization: organization)
        create(:address, addressable: organization, street_address: "PO Box 1477", city: "Victorville", state: "CA", zip_code: "92393")
        payment = create(:payment, type: "CashPayment", amount_cents: 150_000)
        create(:allocation, source: payment, allocatable: registration, amount: 150_000)
      end

      it "addresses the receipt to the organization but keeps the registrant as attention" do
        receipt = described_class.from_registration(registration)

        expect(receipt.bill_to_name).to eq("Example Family Services")
        expect(receipt.attention).to eq("Helena Lopez")
        expect(receipt.bill_to_address_lines).to eq([ "PO Box 1477", "Victorville, CA 92393" ])
        expect(receipt.client_id).to eq(organization.id)
      end
    end

    context "for a transferred-in registration" do
      let(:new_event) { create(:event, title: "On-Demand Follow-up", cost_cents: 40_000) }

      it "documents the source event's charge and payments, not the new event's" do
        payment = create(:payment, type: "CashPayment", amount_cents: 150_000)
        create(:allocation, source: payment, allocatable: registration, amount: 150_000)
        transferred_in = create(:event_registration, event: new_event, registrant: registrant,
          transferred_from_registration: registration)

        receipt = described_class.from_registration(transferred_in)

        expect(receipt.line_items.first.description).to eq("AWBW 2-Day Art Facilitator Training")
        expect(receipt.total_cents).to eq(150_000)
        expect(receipt.amount_paid_cents).to eq(150_000)
        expect(receipt.balance_cents).to eq(0)
      end

      it "documents the first event's charge two transfers along, with money from every stop" do
        create(:allocation, source: create(:payment, type: "CashPayment", amount_cents: 50_000),
          allocatable: registration, amount: 50_000)
        middle = create(:event_registration, registrant: registrant, status: "transferred_out",
          transferred_from_registration: registration)
        create(:allocation, source: create(:payment, type: "CashPayment", amount_cents: 100_000),
          allocatable: middle, amount: 100_000)
        latest = create(:event_registration, event: new_event, registrant: registrant,
          transferred_from_registration: middle)

        receipt = described_class.from_registration(latest)

        expect(receipt.line_items.first.description).to eq("AWBW 2-Day Art Facilitator Training")
        expect(receipt.amount_paid_cents).to eq(150_000)
        expect(receipt.balance_cents).to eq(0)
      end

      it "reconciles to zero when the balance was finished on the new registration" do
        create(:allocation, source: create(:payment, type: "CashPayment", amount_cents: 50_000),
          allocatable: registration, amount: 50_000)
        transferred_in = create(:event_registration, event: new_event, registrant: registrant,
          transferred_from_registration: registration)
        create(:allocation, source: create(:payment, type: "CashPayment", amount_cents: 100_000),
          allocatable: transferred_in, amount: 100_000)

        receipt = described_class.from_registration(transferred_in)

        expect(receipt.amount_paid_cents).to eq(150_000)
        expect(receipt.balance_cents).to eq(0)
      end
    end
  end
end
