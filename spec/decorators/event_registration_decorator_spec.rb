require "rails_helper"

RSpec.describe EventRegistrationDecorator, type: :decorator do
  describe ".status_count_badge" do
    it "labels the count with the status in lower case, in that status's colors" do
      badge = described_class.status_count_badge("no_show", 2)

      expect(badge[:label]).to eq("2 no show")
      expect(badge[:icon]).to eq(described_class::ATTENDANCE_STATUS_ICONS["no_show"])
      expect(badge[:classes]).to eq(described_class::ATTENDANCE_STATUS_CLASSES["no_show"])
    end
  end

  describe "transfer money CSV cells" do
    it "splits a transfer's money into this registration's own cells and the other registration's cells" do
      source = create(:event_registration, event: create(:event, cost_cents: 10_000), status: "transferred_out")
      registration = create(:event_registration, registrant: source.registrant, transferred_from_registration: source)
      create(:allocation, source: create(:payment, amount_cents: 6_000, amount_cents_remaining: nil), allocatable: source, amount: 6_000)
      create(:allocation, source: create(:payment, amount_cents: 1_000, amount_cents_remaining: nil), allocatable: registration, amount: 1_000)
      create(:allocation, source: create(:discount, amount_cents: 500), allocatable: registration, amount: 500)
      ce = create(:continuing_education_registration, event_registration: source, cost_cents: 3_000)
      create(:allocation, source: create(:payment, amount_cents: 2_500, amount_cents_remaining: 2_500), allocatable: ce, amount: 2_500)

      decorated = registration.decorate
      expect(decorated.own_money_csv_cells).to eq([ "$15", "$10", "", "$5" ])
      expect(decorated.other_transfer_money_csv_cells).to eq([ "$60", "$60", "", "" ])
      expect(decorated.other_transfer_ce_paid_csv_cell).to eq("$25")
      expect(source.reload.decorate.other_transfer_money_csv_cells).to eq([ "$15", "$10", "", "$5" ])
    end

    it "leaves the other-registration cells blank without a transfer" do
      registration = create(:event_registration)
      create(:allocation, source: create(:payment, amount_cents: 1_000, amount_cents_remaining: nil), allocatable: registration, amount: 1_000)

      expect(registration.decorate.other_transfer_money_csv_cells).to eq([ "", "", "", "" ])
      expect(registration.decorate.other_transfer_ce_paid_csv_cell).to eq("")
    end
  end

  describe "#ticket_merge_note" do
    let(:registration) { create(:event_registration) }
    let(:kept) { create(:event_registration, event: registration.event) }

    def note_for(history, kept_history: [ 0, [] ])
      registration.decorate.ticket_merge_note(history, kept: kept, kept_history: kept_history)
    end

    it "gives the registrant's email total and says none carried the link" do
      expect(note_for([ 4, [] ])).not_to include("Next:")
      expect(note_for([ 4, [] ])).to include("Stops working: </span>", "was sent", "4 emails", "none carried their ticket link (#{registration.slug})")
    end

    it "lists each email that carried the link" do
      emails = [ "Your ticket", "Reminder" ].map do |subject|
        create(:notification, email_subject: subject, delivered_at: Time.zone.local(2026, 11, 3))
      end
      note = note_for([ 5, emails ])

      expect(note).to include("Next: open the", "/registration/#{kept.slug}", "Resend confirmation email", "5 emails", "2 emails", "query=#{CGI.escape(registration.slug)}")
      expect(note).to include("Your ticket", "Reminder", "/notifications/#{emails.first.id}")
      expect(note).to include(">Nov 3, 2026 · <a")
    end

    it "names the registrant with their person id" do
      expect(note_for([ 0, [] ])).to include("(##{registration.registrant.id})")
    end

    it "shows the kept registration's emails as the link that keeps working" do
      email = create(:notification, email_subject: "Kept ticket", delivered_at: Time.zone.local(2026, 12, 8))
      note = note_for([ 2, [] ], kept_history: [ 3, [ email ] ])

      expect(note).to include("Keeps working: </span>", "(##{kept.registrant.id})", "3 emails", "1 email", "(#{kept.slug}):", "Kept ticket")
    end

    it "says to resend the kept ticket only if needed when it already went out" do
      sent = [ create(:notification, delivered_at: Time.zone.local(2026, 12, 8)) ]

      expect(note_for([ 2, sent ], kept_history: [ 1, sent ])).to include("Next, if needed: open the")
    end

    it "leaves out the kept side when the kept registration has no ticket link" do
      kept.update_column(:slug, nil)

      expect(note_for([ 2, [] ])).not_to include("Keeps working")
    end
  end

  describe ".ticket_choice_note" do
    it "gives each registrant's email total and itemizes the emails carrying their link" do
      keep, other = create_list(:event_registration, 2)
      email = create(:notification, email_subject: "Your ticket", delivered_at: Time.zone.local(2026, 11, 3))
      note = described_class.ticket_choice_note(keep => [ 2, [] ], other => [ 3, [ email ] ])

      expect(note).to include("(##{keep.registrant.id})", "2 emails", "none carried their ticket link (#{keep.slug})")
      expect(note).to include("(##{other.registrant.id})", "3 emails", "1 email", "(#{other.slug}):", "Your ticket", "Nov 3, 2026")
    end
  end

  describe "attendance-status presentation" do
    it "maps a known status to its pill classes and icon" do
      reg = create(:event_registration, status: "attended").decorate
      expect(reg.attendance_status_classes).to eq("bg-green-50 text-green-700 border-green-200")
      expect(reg.attendance_status_icon).to eq("fa-circle-check")
    end

    it "falls back to neutral styling for an unmapped status" do
      reg = create(:event_registration, status: "registered").decorate
      allow(reg).to receive(:status).and_return("mystery")
      expect(reg.attendance_status_classes).to eq("bg-gray-50 text-gray-500 border-gray-200")
      expect(reg.attendance_status_icon).to eq("fa-question")
    end

    it "leads a transferred-out no-show's badge with the no-show outcome" do
      reg = create(:event_registration, status: "no_show")
      reg.update!(status: "transferred_out")
      expected = { label: "No show", classes: "text-red-600" }
      expect(reg.decorate.pre_transfer_outcome).to eq(expected)
      expect(reg.decorate.attendance_status_badge).to include(label: "Transferred out", outcome: expected)
    end

    it "leads a transferred-out cancellation's badge with the cancelled outcome" do
      reg = create(:event_registration, status: "cancelled")
      reg.update!(status: "transferred_out")
      expect(reg.decorate.pre_transfer_outcome).to eq({ label: "Cancelled", classes: "text-gray-500" })
    end

    it "adds no outcome when there's no prior outcome to note" do
      expect(create(:event_registration, status: "transferred_out").decorate.pre_transfer_outcome).to be_nil
      expect(create(:event_registration, status: "no_show").decorate.pre_transfer_outcome).to be_nil
    end
  end

  describe "#affiliation_choice_label" do
    it "combines the event date, title, and linked orgs, omitting the registrant" do
      event = create(:event, title: "Spring Training", start_date: Time.zone.parse("2026-03-14 10:00"))
      org = create(:organization, name: "Sunrise House")
      reg = create(:event_registration, event: event, organizations: [ org ]).decorate

      expect(reg.affiliation_choice_label).to eq("2026-03-14 Spring Training — Sunrise House")
    end

    it "drops the org clause when the registration has no linked org" do
      event = create(:event, title: "Spring Training", start_date: Time.zone.parse("2026-03-14 10:00"))
      reg = create(:event_registration, event: event, organizations: []).decorate

      expect(reg.affiliation_choice_label).to eq("2026-03-14 Spring Training")
    end
  end

  describe "#deletion_blocked_reason" do
    it "returns nil for a deletable registration" do
      reg = create(:event_registration, status: "registered")
      expect(reg.decorate.deletion_blocked_reason).to be_nil
    end

    it "explains a payment allocation, noting reverted payments still count" do
      reg = create(:event_registration, status: "registered")
      payment = create(:payment, person: reg.registrant, amount_cents: 1000, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 1000)

      reason = reg.decorate.deletion_blocked_reason
      expect(reason).to include("financial records")
      expect(reason).to include("reverted payments still count")
    end

    it "explains a non-payment allocation such as a discount" do
      reg = create(:event_registration, status: "registered")
      discount = create(:discount)
      create(:allocation, source: discount, allocatable: reg, amount: -500)

      reason = reg.decorate.deletion_blocked_reason
      expect(reason).to include("financial records")
      expect(reason).to include("discounts")
    end

    it "still blocks (and explains) when the only payment has been reverted" do
      reg = create(:event_registration, status: "registered")
      payment = create(:payment, person: reg.registrant, amount_cents: 1000, amount_cents_remaining: nil)
      allocation = create(:allocation, source: payment, allocatable: reg, amount: 1000)
      revert = create(:allocation, source: payment, allocatable: reg, amount: -1000)
      allocation.update!(reverted_id: revert.id)

      expect(reg.decorate.deletable?).to be(false)
      expect(reg.decorate.deletion_blocked_reason).to include("financial records")
    end

    it "blocks (and explains) when its CE registration has payment records" do
      reg = create(:event_registration, status: "registered")
      ce = create(:continuing_education_registration, event_registration: reg, cost_cents: 12_000)
      create(:allocation, source: create(:payment, amount_cents: 12_000, amount_cents_remaining: 12_000),
                          allocatable: ce, amount: 12_000)

      expect(reg.decorate.deletable?).to be(false)
      expect(reg.decorate.deletion_blocked_reason).to include("a CE registration with payment records")
    end

    it "explains recorded attendance, enumerating the outcomes that count" do
      reg = create(:event_registration, status: "attended")
      expect(reg.decorate.deletion_blocked_reason).to eq(
        "Can't be deleted — this registration has an attendance outcome on record (attended, partial, or no-show)."
      )
    end

    it "treats a no-show as a recorded attendance outcome" do
      reg = create(:event_registration, status: "no_show")
      expect(reg.decorate.deletion_blocked_reason).to eq(
        "Can't be deleted — this registration has an attendance outcome on record (attended, partial, or no-show)."
      )
    end

    it "explains a transfer out to another event" do
      reg = create(:event_registration, status: "transferred_out")
      expect(reg.decorate.deletion_blocked_reason).to eq(
        "Can't be deleted — this registration has a transfer to another event."
      )
    end

    it "is deletable (no reason) when transferred in with no allocations" do
      source = create(:event_registration, status: "transferred_out")
      reg = create(:event_registration, status: "registered", transferred_from_registration: source)
      expect(reg.decorate.deletion_blocked_reason).to be_nil
    end

    it "combines both reasons when payment and attendance are present" do
      reg = create(:event_registration, status: "attended")
      payment = create(:payment, person: reg.registrant, amount_cents: 1000, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 1000)

      reason = reg.decorate.deletion_blocked_reason
      expect(reason).to include("financial records")
      expect(reason).to include("an attendance outcome on record")
    end
  end

  describe "#ce_status_badge" do
    subject(:badge) { registration.decorate.ce_status_badge(**opts) }

    let(:registration) { create(:event_registration) }
    let(:opts) { {} }

    def add_ce(number: "LIC-1", cost_cents: 15_000)
      license = create(:professional_license, person: registration.registrant, number: number)
      create(:continuing_education_registration, event_registration: registration,
        professional_license: license, cost_cents: cost_cents)
    end

    def pay(cer, amount)
      payment = create(:payment, person: registration.registrant, amount_cents: amount, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: cer, amount: amount)
    end

    context "when CE isn't in play" do
      it { is_expected.to be_nil }
    end

    context "when a CE registration sits on a placeholder license" do
      before do
        create(:continuing_education_registration, event_registration: registration,
          professional_license: create(:professional_license, :placeholder, person: registration.registrant))
      end

      it "is an amber Needs license # badge" do
        expect(badge.label).to eq("Needs license #")
        expect(badge.classes).to include("amber")
      end
    end

    context "when the license is on file but unpaid" do
      before { add_ce(cost_cents: 15_000) }

      it "shows the balance due in amber" do
        expect(badge.label).to eq("$150 due")
        expect(badge.classes).to include("amber")
      end

      context "with simulate_paid" do
        let(:opts) { { simulate_paid: true } }

        it "previews the blue Approved state" do
          expect(badge.label).to eq("Approved")
          expect(badge.classes).to include("blue")
        end
      end
    end

    context "when paid in full" do
      before { pay(add_ce(cost_cents: 15_000), 15_000) }

      it "is a blue Approved badge" do
        expect(badge.label).to eq("Approved")
        expect(badge.classes).to include("blue")
      end
    end

    context "when an admin denied the CE" do
      before { add_ce(cost_cents: 15_000).update!(denied_at: Time.current) }

      it "is a red Denied badge, even with a balance due" do
        expect(badge.label).to eq("Denied")
        expect(badge.classes).to include("red")
      end

      context "shown to the registrant" do
        let(:opts) { { for_registrant: true } }

        it "reads Not approved" do
          expect(badge.label).to eq("Not approved")
        end
      end
    end

    context "when the certificate has been issued" do
      before do
        cer = add_ce(cost_cents: 15_000)
        pay(cer, 15_000)
        cer.mark_certificate_sent!
      end

      it "is a green Issued badge" do
        expect(badge.label).to eq("Issued")
        expect(badge.classes).to include("green")
      end
    end
  end

  describe "#payment_badges" do
    def badges_for(expected: nil, buddy: false)
      create(:event_registration, expected_payment_method: expected, someone_else_will_pay: buddy)
        .decorate.payment_badges
    end

    it "is empty when nothing is recorded" do
      expect(badges_for).to be_empty
    end

    it "maps a known method to its short label, icon, and classes" do
      badge = badges_for(expected: "Credit card (now)").sole
      expect(badge.short_label).to eq("Card")
      expect(badge.label).to eq("Credit card")
      expect(badge.classes).to include("green")
    end

    it "shows a Buddy badge when someone else will pay" do
      badge = badges_for(buddy: true).sole
      expect(badge.short_label).to eq("Buddy")
      expect(badge.classes).to include("purple")
    end

    it "shows both the method and Buddy when both apply" do
      labels = badges_for(expected: "Check", buddy: true).map(&:short_label)
      expect(labels).to eq(%w[ Check Buddy ])
    end

    it "falls back to a neutral badge showing an unknown/custom value" do
      badge = badges_for(expected: "Wire transfer overseas").sole
      expect(badge.label).to eq("Wire transfer overseas")
      expect(badge.classes).to include("gray")
    end
  end

  describe ".payment_method_filter_choices" do
    it "lists every method plus the buddy-system sentinel" do
      expect(described_class.payment_method_filter_choices).to eq(
        [
          [ "Credit card", "Credit card (now)" ],
          [ "Credit card (later)", "Credit card (later)" ],
          [ "Check", "Check" ],
          [ "Someone else will pay", "someone_else_will_pay" ]
        ]
      )
    end
  end

  describe "#ce_status_sort_key" do
    subject(:sort_key) { registration.decorate.ce_status_sort_key }

    let(:registration) { create(:event_registration) }

    def add_ce(placeholder: false, cost_cents: 15_000)
      license = placeholder ?
        create(:professional_license, :placeholder, person: registration.registrant) :
        create(:professional_license, person: registration.registrant)
      create(:continuing_education_registration, event_registration: registration,
        professional_license: license, cost_cents: cost_cents)
    end

    def pay(cer, amount)
      payment = create(:payment, person: registration.registrant, amount_cents: amount, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: cer, amount: amount)
    end

    context "when the certificate has been issued" do
      before do
        cer = add_ce
        pay(cer, 15_000)
        cer.mark_certificate_sent!
      end

      it { is_expected.to eq(0) }
    end

    context "when paid in full but not issued" do
      before { pay(add_ce, 15_000) }

      it { is_expected.to eq(1) }
    end

    context "when the license is on file but unpaid" do
      before { add_ce }

      it { is_expected.to eq(2) }
    end

    context "when the CE registration sits on a placeholder license" do
      before { add_ce(placeholder: true) }

      it { is_expected.to eq(3) }
    end

    context "when an admin denied the CE" do
      before { add_ce.update!(denied_at: Time.current) }

      it { is_expected.to eq(4) }
    end

    context "when CE isn't in play" do
      it { is_expected.to eq(5) }
    end
  end

  describe "#overpayment_badge" do
    it "returns a warning badge when more is allocated than the registration costs" do
      reg = create(:event_registration, event: create(:event, cost_cents: 1_000))
      create(:allocation, allocatable: reg, amount: 1_000,
        source: create(:payment, amount_cents: 1_000, amount_cents_remaining: 1_000))
      reg.event.update_columns(cost_cents: 600)

      badge = reg.decorate.overpayment_badge

      expect(badge.label).to eq("Check payments")
      expect(badge.icon).to eq("fa-solid fa-triangle-exclamation")
      expect(badge.classes).to include("amber")
    end

    it "returns nil when the registration is not over-allocated" do
      reg = create(:event_registration, event: create(:event, cost_cents: 1_000))
      create(:allocation, allocatable: reg, amount: 1_000,
        source: create(:payment, amount_cents: 1_000, amount_cents_remaining: 1_000))

      expect(reg.decorate.overpayment_badge).to be_nil
    end
  end

  describe "#link_organization_effects" do
    it "names the Facilitator role a training registration confers once marked Attended" do
      event = create(:event, title: "Live training", facilitator_training: true)
      registration = create(:event_registration, event: event)

      expect(registration.decorate.link_organization_effects(position: "Counselor").last)
        .to eq("Records it in #{registration.registrant.first_name}'s affiliations as “Counselor” and as a Facilitator once marked Attended")
    end
  end
end
