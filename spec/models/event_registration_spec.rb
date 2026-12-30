require "rails_helper"

RSpec.describe EventRegistration, type: :model do
  it "offers the same attendance labels in the filters as on the badges" do
    expect(described_class::ATTENDANCE_FILTER_OPTIONS.to_h(&:reverse)).to include(described_class::ATTENDANCE_STATUS_LABELS)
  end

  subject { create(:event_registration) }

  describe "associations" do
    it { should belong_to(:event).required }
    it { should belong_to(:registrant).required }
    it { should have_many(:comments).dependent(:destroy) }
    it { should have_many(:event_registration_organizations).dependent(:destroy) }
    it { should have_many(:organizations).through(:event_registration_organizations) }
  end

  describe "#active?" do
    it "returns true for registered status" do
      reg = create(:event_registration, status: "registered")
      expect(reg).to be_active
    end

    it "returns true for attended status" do
      reg = create(:event_registration, status: "attended")
      expect(reg).to be_active
    end

    it "returns true for incomplete_attendance status" do
      reg = create(:event_registration, status: "incomplete_attendance")
      expect(reg).to be_active
    end

    it "returns false for cancelled status" do
      reg = create(:event_registration, status: "cancelled")
      expect(reg).not_to be_active
    end

    it "returns false for no_show status" do
      reg = create(:event_registration, status: "no_show")
      expect(reg).not_to be_active
    end

    it "returns false for transferred_out status" do
      reg = create(:event_registration, status: "transferred_out")
      expect(reg).not_to be_active
    end
  end

  describe ".active" do
    it "returns only registrations with active statuses" do
      active_reg = create(:event_registration, status: "registered")
      cancelled_reg = create(:event_registration, status: "cancelled")
      no_show_reg = create(:event_registration, status: "no_show")
      transferred_out_reg = create(:event_registration, status: "transferred_out")

      results = EventRegistration.active
      expect(results).to include(active_reg)
      expect(results).not_to include(cancelled_reg, no_show_reg, transferred_out_reg)
    end

    it "includes a transferred-in registration, which keeps its own active status" do
      source = create(:event_registration, status: "transferred_out")
      incoming = create(:event_registration, status: "registered", transferred_from_registration: source)

      expect(EventRegistration.active).to include(incoming)
    end
  end

  describe "search" do
    let(:registrant) { create(:person, first_name: "Fay", last_name: "Finder") }
    let!(:active_reg) { create(:event_registration, registrant: registrant, status: "registered") }
    let!(:cancelled_reg) { create(:event_registration, registrant: registrant, status: "cancelled") }
    let!(:transferred_out_reg) { create(:event_registration, registrant: registrant, status: "transferred_out") }
    let!(:incoming_reg) do
      create(:event_registration, registrant: registrant, status: "registered",
             transferred_from_registration: create(:event_registration, status: "transferred_out"))
    end

    it ".remote_search spans every event and every status" do
      results = EventRegistration.remote_search("Finder")

      expect(results).to include(active_reg, cancelled_reg, transferred_out_reg, incoming_reg)
    end

    it ".remote_search matches the event title" do
      event = create(:event, title: "Quiet Retreat")
      registration = create(:event_registration, event: event, registrant: create(:person))

      expect(EventRegistration.remote_search("Retreat")).to include(registration)
    end

    it "#remote_search_label appends the status only for inactive registrations" do
      expect(active_reg.remote_search_label[:label]).to end_with("(##{active_reg.id})")
      expect(cancelled_reg.remote_search_label[:label]).to end_with("(##{cancelled_reg.id}, cancelled)")
    end
  end

  describe "transfer trail" do
    let(:source) { create(:event_registration, status: "transferred_out") }
    let!(:incoming) { create(:event_registration, status: "registered", transferred_from_registration: source) }

    it "dates the incoming registration by the original one" do
      source.update_columns(created_at: Time.zone.local(2026, 3, 4, 15))
      incoming.update_columns(created_at: Time.zone.local(2026, 5, 1, 15))

      expect(incoming.registered_on).to eq(Date.new(2026, 3, 4))
      expect(source.registered_on).to eq(Date.new(2026, 3, 4))
    end

    it "dates a registration by the program's time zone" do
      evening = create(:event_registration, created_at: Time.find_zone(Event::PROGRAM_ZONE).local(2026, 2, 3, 22))

      expect(evening.registered_on).to eq(Date.new(2026, 2, 3))
    end

    it "dates a registration transferred twice by the first one" do
      source.update_columns(created_at: Time.zone.local(2026, 3, 4, 15))
      incoming.update_columns(status: "transferred_out")
      again = create(:event_registration, transferred_from_registration: incoming)

      expect(again.registered_on).to eq(Date.new(2026, 3, 4))
    end

    it "links the incoming registration back to the one it came from" do
      expect(incoming.transferred_from_registration).to eq(source)
      expect(source.reload.transferred_to_registration).to eq(incoming)
    end

    it "identifies an in by the back-link, not by status" do
      expect(incoming).to be_transferred_in
      expect(incoming).not_to be_transferred_out
      expect(create(:event_registration, status: "registered")).not_to be_transferred_in
    end

    it "identifies an out by its terminal status" do
      expect(source).to be_transferred_out
      expect(source).not_to be_transferred_in
    end

    it "reports a pending destination only while an out has no incoming record" do
      pending = create(:event_registration, status: "transferred_out")
      expect(pending).to be_transfer_destination_pending
      expect(source).not_to be_transfer_destination_pending
      expect(incoming).not_to be_transfer_destination_pending
    end

    it "locks editing only once transferred out" do
      expect(source).to be_editing_locked
      expect(incoming).not_to be_editing_locked
      expect(create(:event_registration, status: "registered")).not_to be_editing_locked
    end

    it "records the prior status when a reg is transferred out, so it can be restored" do
      reg = create(:event_registration, status: "attended")
      expect { reg.update!(status: "transferred_out") }
        .to change { reg.status_before_transfer }.from(nil).to("attended")
    end

    it "nullifies the back-link if the source is destroyed" do
      source.update_column(:status, "registered") # bypass the deletion guard for the test
      source.destroy
      expect(incoming.reload.transferred_from_registration_id).to be_nil
    end

    it "scopes .transferred_in to registrations with a back-link" do
      plain = create(:event_registration, status: "registered")
      expect(EventRegistration.transferred_in).to include(incoming)
      expect(EventRegistration.transferred_in).not_to include(plain, source)
    end

    it "routes the transferred_in filter value through .attendance_status to the FK" do
      plain = create(:event_registration, status: "registered")
      results = EventRegistration.attendance_status("transferred_in")
      expect(results).to include(incoming)
      expect(results).not_to include(plain, source)
    end

    it "still filters real statuses through .attendance_status" do
      expect(EventRegistration.attendance_status("transferred_out")).to include(source)
      expect(EventRegistration.attendance_status("transferred_out")).not_to include(incoming)
    end

    it "annotates the reporting label for an incoming registration" do
      expect(incoming.attendance_status_report_label).to eq("Registered (transferred in)")
      expect(source.attendance_status_report_label).to eq("Transferred out")
    end

    it "keeps a no-show or partial attendance on record after the reg transfers out" do
      no_show = create(:event_registration, status: "no_show")
      no_show.update!(status: "transferred_out")
      partial = create(:event_registration, status: "incomplete_attendance")
      partial.update!(status: "transferred_out")
      expect(no_show.pre_transfer_outcome_label).to eq("No show")
      expect(no_show.attendance_status_report_label).to eq("No show → Transferred out")
      expect(partial.pre_transfer_outcome_label).to eq("Partial")
    end

    it "keeps a cancellation on record after the reg transfers out" do
      cancelled = create(:event_registration, status: "cancelled")
      cancelled.update!(status: "transferred_out")
      expect(cancelled.attendance_status_report_label).to eq("Cancelled → Transferred out")
    end

    it "notes no prior outcome when the reg transferred out while registered or attended" do
      attended = create(:event_registration, status: "attended")
      attended.update!(status: "transferred_out")
      expect(attended.pre_transfer_outcome_label).to be_nil
      expect(source.pre_transfer_outcome_label).to be_nil
    end

    it "offers a Transferred in filter option backed by the FK value" do
      expect(EventRegistration::ATTENDANCE_FILTER_OPTIONS).to include([ "Transferred in", "transferred_in" ])
    end

    it "scopes .not_transferred_in to registrations without a back-link" do
      plain = create(:event_registration, status: "registered")
      expect(EventRegistration.not_transferred_in).to include(plain, source)
      expect(EventRegistration.not_transferred_in).not_to include(incoming)
    end

    it "scopes .holding_money to both halves of a transfer, not cancelled or no-show regs" do
      cancelled = create(:event_registration, status: "cancelled")
      no_show = create(:event_registration, status: "no_show")

      expect(EventRegistration.holding_money).to include(source, incoming)
      expect(EventRegistration.holding_money).not_to include(cancelled, no_show)
    end

    describe "financials live on the source" do
      let(:paid_event) { create(:event, cost_cents: 10_000) }
      let(:source) { create(:event_registration, event: paid_event, status: "transferred_out") }
      let!(:incoming) do
        create(:event_registration, event: create(:event, cost_cents: 10_000),
          status: "registered", transferred_from_registration: source)
      end

      it "labels an unpaid balance as Due, since it's payable on this reg" do
        expect(incoming.payment_status_label).to eq("Due")
      end

      it "derives payment access from the source registration" do
        expect(incoming.payment_access_granted?).to be(false)

        create(:allocation, allocatable: source, amount: 10_000,
          source: create(:payment, person: source.registrant, amount_cents: 10_000, amount_cents_remaining: nil))
        expect(incoming.reload.payment_access_granted?).to be(true)
      end

      context "with money on both registrations" do
        def allocate(registration, amount)
          create(:allocation, allocatable: registration, amount: amount,
            source: create(:payment, person: source.registrant, amount_cents: amount, amount_cents_remaining: amount))
        end

        it "settles one balance from the source's payments and its own" do
          allocate(source, 4_000)
          allocate(incoming, 6_000)

          expect(incoming.reload.remaining_cost).to eq(0)
          expect(incoming).to be_paid_in_full
          expect(incoming.payment_access_granted?).to be(true)
          expect(incoming.payment_status_label).to eq("Paid")
        end

        it "reads the transferred-out registration as paid once the shared balance is" do
          allocate(source, 4_000)
          expect(source.reload.payment_status_label).to eq("Due")
          expect(EventRegistration.payment_status("unpaid")).to include(source)

          allocate(incoming, 6_000)
          expect(source.reload).to be_paid_in_full
          expect(source.payment_status_label).to eq("Paid")
          expect(EventRegistration.payment_status("paid")).to include(source)
          expect(EventRegistration.payment_status("unpaid")).not_to include(source)
        end

        it "still owes what neither registration has covered" do
          allocate(source, 4_000)
          allocate(incoming, 1_000)

          expect(incoming.reload.remaining_cost).to eq(5_000)
          expect(incoming).to be_partially_paid
          expect(incoming.payment_status_label).to eq("Due")
        end

        it "lists the allocations from both registrations" do
          old_payment = allocate(source, 4_000)
          new_payment = allocate(incoming, 1_000)

          expect(incoming.billing_allocations).to contain_exactly(old_payment, new_payment)
        end

        it "rejects an allocation beyond the combined balance" do
          allocate(source, 8_000)

          overpayment = build(:allocation, allocatable: incoming, amount: 3_000,
            source: create(:payment, person: source.registrant, amount_cents: 3_000, amount_cents_remaining: 3_000))

          expect(overpayment).not_to be_valid
          expect(overpayment.errors.full_messages.to_sentence).to include("Remaining: $20")
        end

        it "puts a split-paid reg in .paid_in_full, not .not_paid_in_full" do
          allocate(source, 4_000)
          allocate(incoming, 6_000)

          expect(EventRegistration.paid_in_full).to include(incoming)
          expect(EventRegistration.not_paid_in_full).not_to include(incoming)
        end

        it "adds back a source-held scholarship across both registrations" do
          scholarship = create(:scholarship, recipient: source.registrant, amount_cents: 4_000)
          create(:allocation, source: scholarship, allocatable: source, amount: 4_000)
          allocate(incoming, 1_000)

          expect(incoming.reload.remaining_cost_without(scholarship)).to eq(9_000)
        end
      end

      it "points a transferred-out reg's balance at its new registration" do
        source.update!(status: "transferred_out")

        expect(source.reload.billing_registration).to eq(incoming)
        expect(incoming.billing_registration).to eq(incoming)
      end

      it "follows a chained transfer to the registration the registrant holds now" do
        source.update!(status: "transferred_out")
        incoming.update!(status: "transferred_out")
        last = create(:event_registration, transferred_from_registration: incoming)

        expect(source.reload.billing_registration).to eq(last)
        expect(incoming.reload.billing_registration).to eq(last)
      end

      it "keeps its own balance while the transfer has no destination" do
        pending_out = create(:event_registration, status: "transferred_out")

        expect(pending_out.billing_registration).to eq(pending_out)
      end

      it "grants access from its own intends-to-pay flag without marking it paid" do
        incoming.update!(intends_to_pay: true)

        expect(incoming.payment_access_granted?).to be(true)
        expect(incoming).not_to be_paid_in_full
        expect(incoming.payment_status_label).to eq("Intends to pay")
      end

      it "inherits intends to pay from the locked source" do
        source.update!(intends_to_pay: true)

        expect(incoming.reload).to be_intends_to_pay
        expect(incoming.payment_access_granted?).to be(true)
        expect(EventRegistration.payment_status("intends_to_pay")).to include(incoming)
      end
    end

    describe "scholarship recognition across a transfer" do
      let(:source) { create(:event_registration, event: create(:event, cost_cents: 5_000), status: "transferred_out") }
      let!(:incoming) { create(:event_registration, status: "registered", transferred_from_registration: source) }

      it "designates a transferred-in reg a scholarship recipient via the source award" do
        scholarship = create(:scholarship, recipient: source.registrant, amount_cents: 5_000)
        create(:allocation, source: scholarship, allocatable: source, amount: 5_000)

        expect(incoming.effective_scholarship).to eq(scholarship)
        expect(incoming).to be_scholarship_recipient
        # ...without the award becoming one of its own (dollars stay on the source).
        expect(incoming.scholarship?).to be(false)
      end

      it "is not a recipient when the source has no scholarship" do
        expect(incoming.effective_scholarship).to be_nil
        expect(incoming).not_to be_scholarship_recipient
      end

      it "uses a reg's own scholarship when present" do
        own = create(:event_registration, event: create(:event, cost_cents: 3_000), status: "registered")
        scholarship = create(:scholarship, recipient: own.registrant, amount_cents: 3_000)
        create(:allocation, source: scholarship, allocatable: own, amount: 3_000)

        expect(own.effective_scholarship).to eq(scholarship)
        expect(own).to be_scholarship_recipient
      end

      it "includes both the source's award and one added on the transferred-in reg, oldest first" do
        source_award = create(:scholarship, recipient: source.registrant, amount_cents: 4_000)
        create(:allocation, source: source_award, allocatable: source, amount: 4_000)
        own_award = create(:scholarship, recipient: incoming.registrant, amount_cents: 1_000)
        create(:allocation, source: own_award, allocatable: incoming, amount: 1_000)

        expect(incoming.reload.effective_scholarships).to eq([ source_award, own_award ])
      end

      it "walks a chain of transfers back to the award" do
        scholarship = create(:scholarship, recipient: source.registrant, amount_cents: 5_000)
        create(:allocation, source: scholarship, allocatable: source, amount: 5_000)
        incoming.update!(status: "transferred_out")
        latest = create(:event_registration, status: "registered", transferred_from_registration: incoming)

        expect(latest.effective_scholarships).to contain_exactly(scholarship)
      end

      context "with the award on the source" do
        let!(:scholarship) { create(:scholarship, recipient: source.registrant, amount_cents: 5_000, tasks_completed: false) }

        before { create(:allocation, source: scholarship, allocatable: source, amount: 5_000) }

        it "shows the award as awarded only once its agreement is signed" do
          expect(incoming.scholarship_awarded?).to be(false)

          scholarship.accept_agreement!

          expect(incoming.reload.scholarship_awarded?).to be(true)
        end

        it "reads a decline on the source" do
          expect(incoming.scholarship_declined?).to be(false)

          scholarship.decline_agreement!("Timing no longer works")

          expect(incoming.reload.scholarship_declined?).to be(true)
        end

        it "opens the survey gate once the source agreement is signed" do
          expect(incoming.recipient_survey_agreement_signed?).to be(false)

          scholarship.accept_agreement!

          expect(incoming.reload.recipient_survey_agreement_signed?).to be(true)
        end

        it "holds scholarship tasks open until they are done on the source" do
          expect(incoming.scholarship_tasks_met?).to be(false)

          scholarship.update!(tasks_completed: true)

          expect(incoming.reload.scholarship_tasks_met?).to be(true)
        end

        it "lets a declined source award release the tasks" do
          scholarship.decline_agreement!("Timing no longer works")

          expect(incoming.reload.scholarship_tasks_met?).to be(true)
        end

        context "at an ended event the registrant attended" do
          before { incoming.update!(event: create(:event, :ended), status: "attended") }

          it "waits for the source award's tasks before unlocking the certificate" do
            expect(incoming.certificate_available?).to be(false)

            scholarship.update!(tasks_completed: true)

            expect(incoming.reload.certificate_available?).to be(true)
          end

          it "keeps a certificate that was already issued available" do
            incoming.update!(certificate_sent_at: Time.current)

            expect(incoming.reload.certificate_available?).to be(true)
          end
        end
      end
    end

    describe "#detach_from_transfer!" do
      it "moves money paid on the destination back to the source and unlinks it" do
        allocation = create(:allocation, allocatable: incoming, amount: 500,
          source: create(:payment, person: incoming.registrant, amount_cents: 500, amount_cents_remaining: 500))

        incoming.detach_from_transfer!

        expect(allocation.reload.allocatable).to eq(source)
        expect(incoming.reload.transferred_from_registration).to be_nil
      end

      it "keeps a request made fresh on the destination" do
        incoming.update!(scholarship_requested: true)

        incoming.detach_from_transfer!

        expect(incoming.reload).to be_scholarship_requested
      end
    end

    describe "#stands_apart_from_transfer?" do
      let(:destination_event) { create(:event) }

      it "is false for a new registration, the source itself, or the source's own destination" do
        expect(EventRegistration.new(event: destination_event).stands_apart_from_transfer?(source)).to be(false)
        expect(source.stands_apart_from_transfer?(source)).to be(false)
        expect(incoming.stands_apart_from_transfer?(source)).to be(false)
      end

      it "is false for an existing registration with no money or transfer of its own" do
        existing = create(:event_registration, registrant: source.registrant, event: destination_event)

        expect(existing.stands_apart_from_transfer?(source)).to be(false)
      end

      it "is true for an existing registration holding its own money" do
        existing = create(:event_registration, registrant: source.registrant, event: destination_event)
        create(:allocation, allocatable: existing, amount: 500,
          source: create(:payment, person: source.registrant, amount_cents: 500, amount_cents_remaining: 500))

        expect(existing.stands_apart_from_transfer?(source)).to be(true)
      end

      it "is true for an existing registration another transfer points at" do
        other_source = create(:event_registration, registrant: source.registrant, status: "transferred_out")
        existing = create(:event_registration, registrant: source.registrant, event: destination_event,
          transferred_from_registration: other_source)

        expect(existing.stands_apart_from_transfer?(source)).to be(true)
      end
    end
  end

  describe "#link_submitted_organization!" do
    let(:registration) { create(:event_registration) }
    let(:organization) { create(:organization) }
    let(:submission) { create(:form_submission, person: registration.registrant) }

    it "links the org once, pinned to the submission" do
      2.times { registration.link_submitted_organization!(organization, submission: submission) }

      link = registration.event_registration_organizations.sole
      expect(link.organization).to eq(organization)
      expect(link.form_submission).to eq(submission)
    end

    it "links an extra org unpinned when another org already holds the submission" do
      registration.link_submitted_organization!(organization, submission: submission)
      extra = registration.link_submitted_organization!(create(:organization), submission: submission)

      expect(extra.form_submission).to be_nil
      expect(registration.event_registration_organizations.find_by(organization: organization).form_submission).to eq(submission)
    end
  end

  describe ".registrant_name" do
    it "matches a registrant by their legal first name and last name" do
      match = create(:event_registration,
        registrant: create(:person, first_name: "Bob", legal_first_name: "Robert", last_name: "Smith"))
      other = create(:event_registration,
        registrant: create(:person, first_name: "Jane", last_name: "Doe"))

      results = EventRegistration.registrant_name("robertsmith")
      expect(results).to include(match)
      expect(results).not_to include(other)
    end
  end

  describe ".keyword" do
    it "matches a registrant by their legal first name and last name" do
      match = create(:event_registration,
        registrant: create(:person, first_name: "Bob", legal_first_name: "Robert", last_name: "Smith"))
      other = create(:event_registration,
        registrant: create(:person, first_name: "Jane", last_name: "Doe"))

      results = EventRegistration.keyword("robert smith")
      expect(results).to include(match)
      expect(results).not_to include(other)
    end
  end

  describe "CE certification (two-record model, #1944)" do
    let(:origin_event) { create(:event, ce_hours_offered: 6, start_date: 3.days.ago, end_date: 1.day.ago) }
    let(:dest_event) { create(:event, ce_hours_offered: 6, start_date: 3.days.ago, end_date: 1.day.ago) }
    let(:person) { create(:person) }
    let(:license) { create(:professional_license, person: person) }
    let!(:source) { create(:event_registration, event: origin_event, registrant: person, status: "transferred_out") }
    let!(:destination) { create(:event_registration, event: dest_event, registrant: person, status: "attended", transferred_from_registration: source) }

    it "certifies each registration's own CE records" do
      dest_ce = destination.continuing_education_registrations.create!(
        professional_license: license, hours: 6, cost_cents: 0, skip_event_defaults: true)

      destination.mark_ce_certificate_issued!(true)
      expect(dest_ce.reload.certificate_sent?).to be(true)
      expect(destination.reload.ce_certificate_issued?).to be(true)
    end

    it "keeps an already-issued CE certificate's date when issuing the rest" do
      issued_on = 2.weeks.ago.change(usec: 0)
      issued = destination.continuing_education_registrations.create!(
        professional_license: license, hours: 6, cost_cents: 0, skip_event_defaults: true, certificate_sent_at: issued_on)
      pending = destination.continuing_education_registrations.create!(
        professional_license: create(:professional_license, person: person), hours: 6, cost_cents: 0, skip_event_defaults: true)

      destination.mark_ce_certificate_issued!(true)

      expect(issued.reload.certificate_sent_at).to eq(issued_on)
      expect(pending.reload.certificate_sent_at).to be_present
    end

    it "keeps the event certificate's date when it's already issued" do
      issued_on = 2.weeks.ago.change(usec: 0)
      destination.update!(certificate_sent_at: issued_on)

      destination.mark_certificate_issued!(true)

      expect(destination.reload.certificate_sent_at).to eq(issued_on)
    end

    it "does not reach across the transfer link to the other reg's CE" do
      source_stub = source.continuing_education_registrations.create!(
        professional_license: license, hours: 0, cost_cents: 0, skip_event_defaults: true)
      dest_ce = destination.continuing_education_registrations.create!(
        professional_license: license, hours: 6, cost_cents: 0, skip_event_defaults: true)

      destination.mark_ce_certificate_issued!(true)
      expect(dest_ce.reload.certificate_sent?).to be(true)
      expect(source_stub.reload.certificate_sent?).to be(false)
    end
  end

  describe "#ce_paid_in_full? across a transfer (#1944 split model)" do
    let(:person) { create(:person) }
    let(:license) { create(:professional_license, person: person) }
    let(:origin_event) { create(:event, ce_hours_offered: 6, ce_hours_cost_cents: 15_000) }
    let(:dest_event) { create(:event, ce_hours_offered: 6, ce_hours_cost_cents: 15_000) }
    let!(:source) { create(:event_registration, event: origin_event, registrant: person, status: "transferred_out") }
    let!(:ce) do
      create(:continuing_education_registration, event_registration: source,
        professional_license: license, hours: 6, cost_cents: 15_000)
    end
    let!(:destination) do
      create(:event_registration, event: dest_event, registrant: person,
        status: "registered", transferred_from_registration: source)
    end

    def pay_ce(cents)
      create(:allocation, allocatable: ce, amount: cents,
        source: create(:payment, person: person, amount_cents: cents, amount_cents_remaining: nil))
    end

    def transfer!
      EventRegistrationServices::TransferContinuingEducation.new(
        transferred_out: source, destination: destination
      ).call
    end

    context "when CE was paid in full at the origin before transferring" do
      before do
        pay_ce(15_000)
        transfer!
      end

      it "reads the destination reg as CE-paid (the amount due is settled across the chain)" do
        expect(destination.reload.ce_paid_in_full?).to be(true)
      end

      it "offers attendance sign-in on the destination reg until its CE is denied" do
        expect(destination.reload.ce_attendance_available?).to be(true)

        destination.continuing_education_registrations.first.update!(denied_at: Time.current)

        expect(destination.reload.ce_attendance_available?).to be(false)
      end

      it "keeps the paid stub on the source reg CE-paid too" do
        expect(source.reload.ce_paid_in_full?).to be(true)
      end
    end

    context "when only part of the CE cost was paid at the origin" do
      before do
        pay_ce(5_000)
        transfer!
      end

      it "reads the destination reg as not CE-paid — the origin's partial payment does not settle the remaining balance that rode forward" do
        expect(destination.reload.ce_paid_in_full?).to be(false)
      end

      it "grants CE access once the carried balance intends to pay, unless it's denied" do
        carried = destination.continuing_education_registrations.first
        expect(destination.reload.ce_access_granted?).to be(false)

        carried.update!(intends_to_pay: true)
        expect(destination.reload.ce_access_granted?).to be(true)
        expect(destination.ce_paid_in_full?).to be(false)

        carried.update!(denied_at: Time.current)
        expect(destination.reload.ce_access_granted?).to be(false)
      end
    end

    context "when no CE was paid at the origin" do
      before { transfer! }

      it "reads the destination reg as not CE-paid" do
        expect(destination.reload.ce_paid_in_full?).to be(false)
      end
    end

    context "when the transferred-in reg holds no CE record of its own but the source paid CE" do
      before { pay_ce(15_000) }

      it "counts the destination as CE-paid — the chain's only CE record (on the origin) is settled" do
        expect(destination.reload.ce_registered?).to be(false)
        expect(destination.ce_paid_in_full?).to be(true)
      end

      it "does not count it paid when the source's CE is unpaid" do
        ce.allocations.destroy_all
        expect(destination.reload.ce_paid_in_full?).to be(false)
      end
    end
  end

  describe "#sync_attendance_status_to_days!" do
    # A two-day event: start and end one day apart → day_count == 2.
    let(:event) { create(:event, start_date: 12.days.from_now, end_date: 13.days.from_now) }
    let(:registration) { create(:event_registration, event: event, status: "registered") }

    it "flips registered → attended when all days are complete" do
      registration.update!(completed_day_1: true, completed_day_2: true)
      expect(registration.sync_attendance_status_to_days!).to be(true)
      expect(registration.reload.status).to eq("attended")
    end

    it "flips to incomplete_attendance when only some days are complete" do
      registration.update!(completed_day_1: true)
      expect(registration.sync_attendance_status_to_days!).to be(true)
      expect(registration.reload.status).to eq("incomplete_attendance")
    end

    it "rolls back to registered when no days are complete" do
      registration.update!(status: "attended", completed_day_1: false, completed_day_2: false)
      expect(registration.sync_attendance_status_to_days!).to be(true)
      expect(registration.reload.status).to eq("registered")
    end

    it "treats a one-day event as registered/attended with no partial state" do
      one_day = create(:event, start_date: 12.days.from_now, end_date: 12.days.from_now)
      reg = create(:event_registration, event: one_day, status: "registered", completed_day_1: true)
      expect(reg.sync_attendance_status_to_days!).to be(true)
      expect(reg.reload.status).to eq("attended")
    end

    it "returns false and leaves the status untouched when it already matches" do
      registration.update!(completed_day_1: true, completed_day_2: true, status: "attended")
      expect(registration.sync_attendance_status_to_days!).to be(false)
      expect(registration.reload.status).to eq("attended")
    end

    it "never overrides a deliberate inactive status (cancelled / no_show)" do
      %w[ cancelled no_show ].each do |inactive|
        reg = create(:event_registration, event: event, status: inactive, completed_day_1: true, completed_day_2: true)
        expect(reg.sync_attendance_status_to_days!).to be(false)
        expect(reg.reload.status).to eq(inactive)
      end
    end
  end

  describe "#day_completion_carried_to" do
    let(:three_day) { create(:event, start_date: 12.days.from_now, end_date: 14.days.from_now) }  # day_count == 3
    let(:two_day)   { create(:event, start_date: 12.days.from_now, end_date: 13.days.from_now) }   # day_count == 2

    it "carries each day forward per-index when the destination has at least as many days" do
      reg = create(:event_registration, event: two_day, completed_day_1: true, completed_day_2: false)
      carried = reg.day_completion_carried_to(three_day.day_count)
      expect(carried).to include("completed_day_1" => true, "completed_day_2" => false, "completed_day_3" => false)
    end

    it "compresses to the front so no completion is lost when the source had more days than the destination" do
      reg = create(:event_registration, event: three_day,
        completed_day_1: true, completed_day_2: true, completed_day_3: true)
      carried = reg.day_completion_carried_to(two_day.day_count)
      # Three complete days, only two slots → both destination days marked.
      expect(carried).to include("completed_day_1" => true, "completed_day_2" => true, "completed_day_3" => false)
    end

    it "compresses the completed count even when the source's completed days had gaps" do
      reg = create(:event_registration, event: three_day,
        completed_day_1: false, completed_day_2: true, completed_day_3: true)
      carried = reg.day_completion_carried_to(two_day.day_count)
      # Two complete days out of three → the destination's two days both fill.
      expect(carried).to include("completed_day_1" => true, "completed_day_2" => true, "completed_day_3" => false)
    end
  end

  describe "#partial_attendances_elsewhere" do
    let(:person) { create(:person) }
    let(:registration) { create(:event_registration, registrant: person, event: create(:event, start_date: 5.months.from_now, end_date: 5.months.from_now + 1.day)) }

    it "lists the registrant's partial attendances at other events of the same format" do
      march = create(:event_registration, registrant: person, event: create(:event), status: "incomplete_attendance")
      create(:event_registration, registrant: person, event: create(:event, on_demand: true), status: "incomplete_attendance")
      create(:event_registration, registrant: person, event: create(:event), status: "transferred_out")
      create(:event_registration, registrant: person, event: create(:event), status: "attended")
      create(:event_registration, event: create(:event), status: "incomplete_attendance")

      expect(registration.partial_attendances_elsewhere).to contain_exactly(march)
    end

    it "is empty for a registration that is itself the transfer out" do
      create(:event_registration, registrant: person, event: create(:event), status: "incomplete_attendance")
      registration.update!(status: "transferred_out")

      expect(registration.partial_attendances_elsewhere).to be_empty
    end
  end

  describe "#deletable?" do
    it "returns true for a plain registration with no allocations or attendance" do
      reg = create(:event_registration, status: "registered")
      expect(reg).to be_deletable
    end

    it "returns false when the registration has a payment allocation" do
      reg = create(:event_registration, status: "registered")
      payment = create(:payment, person: reg.registrant, amount_cents: 1000, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 1000)
      expect(reg).not_to be_deletable
    end

    it "returns false when the registration has a scholarship allocation" do
      reg = create(:event_registration, status: "registered")
      scholarship = create(:scholarship, recipient: reg.registrant, amount_cents: 1000)
      create(:allocation, source: scholarship, allocatable: reg, amount: 1000)
      expect(reg).not_to be_deletable
    end

    it "returns false when the registration has an attendance outcome on record" do
      expect(create(:event_registration, status: "attended")).not_to be_deletable
      expect(create(:event_registration, status: "incomplete_attendance")).not_to be_deletable
      expect(create(:event_registration, status: "no_show")).not_to be_deletable
    end

    it "returns true for a cancelled registration with no allocations" do
      # Cancelling is a pre-event withdrawal, not an attendance outcome, so it stays deletable.
      expect(create(:event_registration, status: "cancelled")).to be_deletable
    end

    it "returns false for a transferred-out registration" do
      # The trail to the destination event is history worth keeping.
      expect(create(:event_registration, status: "transferred_out")).not_to be_deletable
    end

    it "returns true for a transferred-in registration with no allocations" do
      # Transferred-in is an ordinary active registration here; the source event's
      # transferred_out record preserves the transfer history.
      source = create(:event_registration, status: "transferred_out")
      incoming = create(:event_registration, status: "registered", transferred_from_registration: source)
      expect(incoming).to be_deletable
    end
  end

  describe "#cancel!" do
    it "marks the registration cancelled" do
      reg = create(:event_registration, status: "registered")
      reg.cancel!
      expect(reg.reload.status).to eq("cancelled")
    end
  end

  describe "releasing scholarships when a registration is cancelled" do
    # Returns a registered registration on a costed event with a $500 scholarship
    # awarded against it (scholarship_requested flagged, as the real award flow does).
    def registration_with_scholarship
      reg = create(:event_registration, event: create(:event, cost_cents: 50_000),
                                         status: "registered", scholarship_requested: true)
      scholarship = create(:scholarship, recipient: reg.registrant, amount_cents: 50_000)
      allocation = create(:allocation, source: scholarship, allocatable: reg, amount: 50_000)
      [ reg, scholarship, allocation ]
    end

    it "zeroes the scholarship award and its allocation via #cancel!" do
      reg, scholarship, allocation = registration_with_scholarship

      reg.cancel!

      expect(scholarship.reload.amount_cents).to eq(0)
      expect(allocation.reload.amount).to eq(0)
    end

    it "zeroes the scholarship on any transition to cancelled (e.g. admin edit form)" do
      reg, scholarship, _allocation = registration_with_scholarship

      reg.update!(status: "cancelled")

      expect(scholarship.reload.amount_cents).to eq(0)
    end

    it "keeps scholarship_requested set and does not re-award when reactivated" do
      reg, scholarship, _allocation = registration_with_scholarship

      reg.cancel!
      reg.update!(status: "registered")

      expect(reg.reload.scholarship_requested).to be(true)
      expect(scholarship.reload.amount_cents).to eq(0)
    end
  end

  # The attendees index composes these two rather than using one fixed scope, so
  # that the same page can also answer "no shows" and "non-trainings".
  describe ".attended composed with .event_type" do
    let!(:training) { create(:event, facilitator_training: true) }
    let!(:other) { create(:event, facilitator_training: false) }
    let!(:attended) { create(:event_registration, event: training, status: "attended") }
    let!(:no_show) { create(:event_registration, event: training, status: "no_show") }
    let!(:other_event) { create(:event_registration, event: other, status: "attended") }

    it "narrows to attended registrations on facilitator trainings" do
      results = EventRegistration.attended.event_type("trainings")
      expect(results).to include(attended)
      expect(results).not_to include(no_show, other_event)
    end

    it "reaches the rows the old fixed scope could never return" do
      expect(EventRegistration.attendance_status("no_show").event_type("trainings")).to include(no_show)
      expect(EventRegistration.attended.event_type("other")).to include(other_event)
    end

    it "passes everything through when neither is applied" do
      expect(EventRegistration.event_type(EventRegistration::FILTER_ALL))
        .to include(attended, no_show, other_event)
    end

    # Same vocabulary as the report suite's Event type filter, which forwards its
    # value straight into the attendees index.
    it "splits trainings by delivery format" do
      on_demand_training = create(:event, facilitator_training: true, on_demand: true)
      on_demand_registration = create(:event_registration, event: on_demand_training, status: "attended")

      expect(EventRegistration.event_type("live")).to include(attended)
      expect(EventRegistration.event_type("live")).not_to include(on_demand_registration, other_event)
      expect(EventRegistration.event_type("on_demand")).to include(on_demand_registration)
      expect(EventRegistration.event_type("on_demand")).not_to include(attended, other_event)
    end

    it "offers the same options the report suite's Event type filter does" do
      expect(EventRegistration::EVENT_TYPE_FILTER_OPTIONS.map(&:last))
        .to eq(%w[ trainings live on_demand other ])
    end
  end

  describe "a partial attendance that transferred out" do
    let(:event) { create(:event) }
    let!(:partial) { create(:event_registration, event: event, status: "incomplete_attendance") }
    let!(:partial_transfer) do
      create(:event_registration, event: event, status: "incomplete_attendance").tap { |reg| reg.update!(status: "transferred_out") }
    end
    let!(:plain_transfer) do
      create(:event_registration, event: event, status: "registered").tap { |reg| reg.update!(status: "transferred_out") }
    end
    let!(:unrecorded_transfer) do
      create(:event_registration, event: event, status: "transferred_out").tap { |reg| reg.update_column(:status_before_transfer, nil) }
    end

    it "matches the partial and transferred out filters, and no other outcome" do
      expect(EventRegistration.attendance_status("incomplete_attendance")).to contain_exactly(partial, partial_transfer)
      expect(EventRegistration.attendance_status("transferred_out")).to contain_exactly(partial_transfer, plain_transfer, unrecorded_transfer)
      expect(EventRegistration.attendance_status("registered")).to contain_exactly(plain_transfer, unrecorded_transfer)
      expect(EventRegistration.attendance_status("attended")).to be_empty
    end

    it "stops matching partial once the transfer is undone to another status" do
      partial_transfer.update!(status: "registered")
      expect(EventRegistration.attendance_status("incomplete_attendance")).to contain_exactly(partial)
    end

    it "finds people to fix at ended events: still registered, or partial and not transferred out" do
      event.update!(start_date: 3.days.ago, end_date: 2.days.ago)
      still_here = create(:event_registration, event: event, status: "registered")
      partial_here = create(:event_registration, event: event, status: "incomplete_attendance")
      partial_in = create(:event_registration, event: event, status: "incomplete_attendance", transferred_from_registration: create(:event_registration))
      upcoming = create(:event, start_date: 1.week.from_now, end_date: 8.days.from_now)
      create(:event_registration, event: upcoming, status: "registered")

      expect(EventRegistration.attendance_status("to_fix")).to contain_exactly(still_here, partial_here, partial, partial_in)
      expect(EventRegistration.to_fix_counts_by_event([ event, upcoming ])).to eq(event.id => 4)
    end

    it "filters through a join" do
      event.update!(facilitator_training: true)
      expect(EventRegistration.event_type("trainings").attendance_status("incomplete_attendance")).to contain_exactly(partial, partial_transfer)
      expect(EventRegistration.event_type("trainings").attendance_status("registered")).to contain_exactly(plain_transfer, unrecorded_transfer)
    end

    it "treats a no-show that transferred out the same way" do
      no_show_transfer = create(:event_registration, event: event, status: "no_show").tap { |reg| reg.update!(status: "transferred_out") }

      expect(EventRegistration.attendance_status("no_show")).to contain_exactly(no_show_transfer)
      expect(EventRegistration.attendance_status("transferred_out")).to include(no_show_transfer)
      expect(EventRegistration.attendance_status("registered")).not_to include(no_show_transfer)
      expect(EventRegistration.outcome_counts_by_event([ event.id ])[event.id]).to include("no_show" => 1, "registered" => 2)
    end

    it "treats a cancellation that transferred out the same way" do
      cancelled_transfer = create(:event_registration, event: event, status: "cancelled").tap { |reg| reg.update!(status: "transferred_out") }

      expect(EventRegistration.attendance_status("cancelled")).to contain_exactly(cancelled_transfer)
      expect(EventRegistration.attendance_status("transferred_out")).to include(cancelled_transfer)
      expect(EventRegistration.attendance_status("registered")).to contain_exactly(plain_transfer, unrecorded_transfer)
      expect(EventRegistration.outcome_counts_by_event([ event.id ])[event.id]).to include("cancelled" => 1, "registered" => 2)
    end

    it "counts each registration under one outcome, matching that outcome's filter" do
      EventRegistration::ATTENDANCE_STATUSES.each { |status| create(:event_registration, event: event, status: status) }
      counts = EventRegistration.outcome_counts_by_event([ event.id ])[event.id]

      expect(counts).to eq("attended" => 1, "incomplete_attendance" => 3, "no_show" => 1, "cancelled" => 1, "registered" => 4)
      expect(counts.values.sum).to eq(event.event_registrations.count)
      EventRegistration::OUTCOME_LABELS.each_key { |outcome| expect(EventRegistration.attendance_status(outcome).count).to eq(counts[outcome]) }
    end
  end

  describe ".status_counts_by_event" do
    it "returns { event_id => { status => count } } across the given events" do
      e1 = create(:event)
      e2 = create(:event)
      create(:event_registration, event: e1, status: "attended")
      create(:event_registration, event: e1, status: "attended")
      create(:event_registration, event: e1, status: "no_show")
      create(:event_registration, event: e2, status: "registered")

      counts = EventRegistration.status_counts_by_event([ e1.id, e2.id ])
      expect(counts[e1.id]).to eq("attended" => 2, "no_show" => 1)
      expect(counts[e2.id]).to eq("registered" => 1)
    end
  end

  describe ".registrant_ids" do
    it "returns registrations for the registrants in a hyphenated id list" do
      person_a = create(:person)
      person_b = create(:person)
      person_c = create(:person)
      reg_a = create(:event_registration, registrant: person_a)
      reg_b = create(:event_registration, registrant: person_b)
      reg_c = create(:event_registration, registrant: person_c)

      results = EventRegistration.registrant_ids("#{person_a.id}-#{person_b.id}")
      expect(results).to include(reg_a, reg_b)
      expect(results).not_to include(reg_c)
    end
  end

  describe ".registrant_sector" do
    it "returns registrations whose registrant belongs to the sector" do
      sector = create(:sector)
      in_sector = create(:person)
      create(:sectorable_item, sector: sector, sectorable: in_sector)
      out_sector = create(:person)
      reg_in = create(:event_registration, registrant: in_sector)
      reg_out = create(:event_registration, registrant: out_sector)

      results = EventRegistration.registrant_sector(sector.id)
      expect(results).to include(reg_in)
      expect(results).not_to include(reg_out)
    end
  end

  describe "location scopes" do
    def registration_working_in(city:, state:, county: nil)
      registration = create(:event_registration)
      organization = create(:organization)
      create(:address, addressable: organization, city:, state:, county:)
      create(:affiliation, person: registration.registrant, organization:)
      registration
    end

    let!(:santa_monica) { registration_working_in(city: "Santa Monica", state: "CA", county: "Los Angeles") }
    let!(:portland) { registration_working_in(city: "Portland", state: "OR", county: "Multnomah") }

    it "matches the work city (case-insensitive, partial) over the registrant's own address" do
      create(:address, addressable: portland.registrant, city: "Santa Monica")

      expect(EventRegistration.located_in(city: "santa")).to contain_exactly(santa_monica)
    end

    it "falls back to the registrant's own address with no active affiliation" do
      unlinked = create(:event_registration)
      create(:address, addressable: unlinked.registrant, city: "Santa Barbara", state: "CA")

      expect(EventRegistration.located_in(city: "santa")).to contain_exactly(santa_monica, unlinked)
    end

    it "matches the work state" do
      expect(EventRegistration.located_in(state: "OR")).to contain_exactly(portland)
    end

    it "matches the work county within a state" do
      expect(EventRegistration.located_in(county: "CA|Los Angeles")).to contain_exactly(santa_monica)
      expect(EventRegistration.located_in(county: "OR|Los Angeles")).to be_empty
    end

    it "passes everything through when no location filter is given" do
      expect(EventRegistration.located_in).to include(santa_monica, portland)
    end

    # One call, not three chained scopes: otherwise someone working in two states
    # matches a city from one and the state from the other.
    it "tests city, state and county against the same work address" do
      two_states = create(:event_registration)
      [ [ "Portland", "OR", "Multnomah" ], [ "Seattle", "WA", "King" ] ].each do |city, state, county|
        organization = create(:organization)
        create(:address, addressable: organization, city:, state:, county:)
        create(:affiliation, person: two_states.registrant, organization:)
      end

      expect(EventRegistration.located_in(city: "Seattle", state: "WA")).to contain_exactly(two_states)
      expect(EventRegistration.located_in(city: "Seattle", state: "OR")).to be_empty
      expect(EventRegistration.located_in(city: "Seattle", county: "OR|Multnomah")).to be_empty
    end

    it "matches nothing when the State and County filters name different states" do
      expect(EventRegistration.located_in(state: "CA", county: "OR|Multnomah")).to be_empty
    end
  end

  describe ".registered_between" do
    let!(:early) { create(:event_registration).tap { |r| r.update_column(:created_at, Time.zone.parse("2026-01-10 09:00")) } }
    let!(:mid) { create(:event_registration).tap { |r| r.update_column(:created_at, Time.zone.parse("2026-02-15 09:00")) } }
    let!(:late) { create(:event_registration).tap { |r| r.update_column(:created_at, Time.zone.parse("2026-03-20 09:00")) } }

    it "filters to registrations created within an inclusive date range" do
      results = EventRegistration.registered_between("2026-02-01", "2026-02-28")
      expect(results).to contain_exactly(mid)
    end

    it "includes registrations created on the end date (end of day)" do
      results = EventRegistration.registered_between(nil, "2026-02-15")
      expect(results).to contain_exactly(early, mid)
    end

    it "treats a blank or unparseable bound as open-ended" do
      expect(EventRegistration.registered_between("2026-02-01", "")).to contain_exactly(mid, late)
      expect(EventRegistration.registered_between("not-a-date", "not-a-date")).to contain_exactly(early, mid, late)
    end
  end

  describe ".comment_text" do
    it "matches registrations whose comment topic or body contains the term" do
      reg_body = create(:event_registration)
      create(:comment, commentable: reg_body, topic: "General", body: "Needs a wheelchair ramp")
      reg_topic = create(:event_registration)
      create(:comment, commentable: reg_topic, topic: "Dietary", body: "n/a")
      reg_none = create(:event_registration)
      create(:comment, commentable: reg_none, topic: "Other", body: "nothing here")

      expect(EventRegistration.comment_text("wheelchair")).to include(reg_body)
      expect(EventRegistration.comment_text("wheelchair")).not_to include(reg_none)
      expect(EventRegistration.comment_text("dietary")).to include(reg_topic)
    end
  end

  describe ".funder_name" do
    it "matches registrations funded by a scholarship whose grant funder name matches" do
      matching_reg = create(:event_registration)
      grant = create(:grant, funder: create(:organization, name: "Big Funder Foundation"))
      scholarship = create(:scholarship, grant: grant, recipient: matching_reg.registrant)
      create(:allocation, source: scholarship, allocatable: matching_reg, amount: 0)

      other_reg = create(:event_registration)
      other = create(:scholarship, grant: create(:grant, funder: create(:organization, name: "Someone Else")),
                     recipient: other_reg.registrant)
      create(:allocation, source: other, allocatable: other_reg, amount: 0)

      results = EventRegistration.funder_name("big funder")
      expect(results).to include(matching_reg)
      expect(results).not_to include(other_reg)
    end
  end

  describe ".submission_status" do
    let(:submission_event) { create(:event) }
    let!(:none_reg) { create(:event_registration, event: submission_event) }
    let!(:single_reg) { create(:event_registration, event: submission_event) }
    let!(:multi_reg) { create(:event_registration, event: submission_event) }

    before do
      create(:form_submission, event: submission_event, person: single_reg.registrant)
      create(:form_submission, event: submission_event, person: multi_reg.registrant)
      create(:form_submission, event: submission_event, person: multi_reg.registrant)
    end

    it "finds registrants with no submission" do
      results = EventRegistration.submission_status("none", submission_event)
      expect(results).to include(none_reg)
      expect(results).not_to include(single_reg, multi_reg)
    end

    it "still finds registrants with no submission when the event has an anonymous one" do
      create(:form_submission, event: submission_event, person: nil)

      expect(EventRegistration.submission_status("none", submission_event)).to include(none_reg)
    end

    it "finds registrants with at least one submission" do
      results = EventRegistration.submission_status("has", submission_event)
      expect(results).to include(single_reg, multi_reg)
      expect(results).not_to include(none_reg)
    end

    it "finds registrants with more than one submission" do
      results = EventRegistration.submission_status("multiple", submission_event)
      expect(results).to include(multi_reg)
      expect(results).not_to include(none_reg, single_reg)
    end
  end

  describe ".scholarship_status agreed" do
    it "matches registrations with an agreement-signed scholarship" do
      agreed_reg = create(:event_registration)
      agreed = create(:scholarship, recipient: agreed_reg.registrant, agreement_signed: true)
      create(:allocation, source: agreed, allocatable: agreed_reg, amount: 0)

      pending_reg = create(:event_registration)
      pending = create(:scholarship, recipient: pending_reg.registrant, agreement_signed: false)
      create(:allocation, source: pending, allocatable: pending_reg, amount: 0)

      results = EventRegistration.scholarship_status("agreed")
      expect(results).to include(agreed_reg)
      expect(results).not_to include(pending_reg)
    end
  end

  describe ".scholarship_status not_agreed" do
    def reg_with_scholarship(status)
      reg = create(:event_registration)
      scholarship = create(:scholarship, recipient: reg.registrant)
      scholarship.update_columns(agreement_response_status: status)
      create(:allocation, source: scholarship, allocatable: reg, amount: 0)
      reg
    end

    it "matches pending and support-requested scholarships, not agreed or declined ones" do
      pending_reg = reg_with_scholarship("pending")
      support_reg = reg_with_scholarship("support_requested")
      agreed_reg = reg_with_scholarship("accepted")
      declined_reg = reg_with_scholarship("declined")
      no_scholarship_reg = create(:event_registration)

      results = EventRegistration.scholarship_status("not_agreed")
      expect(results).to include(pending_reg, support_reg)
      expect(results).not_to include(agreed_reg, declined_reg, no_scholarship_reg)
    end
  end

  describe ".scholarship_status survey options" do
    def event_with_open_survey
      create(:event, cost_cents: 50_000).tap do |event|
        callout = event.registration_ticket_callouts.create!(builtin_key: "scholarship", title: "Scholarship", callout_type: "action")
        callout.registration_ticket_callout_forms.create!(form: create(:form, role: "recipient_survey"), display_from: 1.day.ago)
      end
    end

    let(:event) { event_with_open_survey }

    def recipient(status: "accepted", survey_completed_at: nil)
      reg = create(:event_registration, event: event, post_survey_completed_at: survey_completed_at)
      scholarship = create(:scholarship, recipient: reg.registrant, amount_cents: 1_000)
      scholarship.update_columns(agreement_response_status: status)
      create(:allocation, source: scholarship, allocatable: reg, amount: 1_000)
      reg
    end

    let!(:filled) { recipient(survey_completed_at: 1.day.ago) }
    let!(:outstanding) { recipient }
    let!(:unsigned) { recipient(status: "pending") }
    let!(:declined) { recipient(status: "declined") }
    let!(:no_scholarship) { create(:event_registration, event: event, post_survey_completed_at: 1.day.ago) }

    it "survey_done matches recipients who filled out the survey" do
      expect(EventRegistration.scholarship_status("survey_done")).to contain_exactly(filled)
    end

    it "survey_not_done matches only recipients whose survey is open to them" do
      expect(EventRegistration.scholarship_status("survey_not_done")).to contain_exactly(outstanding)
    end

    it "matches a registration through the award anywhere earlier in its transfer chain" do
      middle = create(:event_registration, event: event_with_open_survey, registrant: outstanding.registrant, transferred_from_registration: outstanding)
      moved_in = create(:event_registration, event: event_with_open_survey, registrant: outstanding.registrant, transferred_from_registration: middle)
      outstanding.update_columns(status: "transferred")
      middle.update_columns(status: "transferred")

      expect(EventRegistration.scholarship_status("survey_not_done")).to include(moved_in)
      moved_in.mark_post_survey_completed!
      expect(EventRegistration.scholarship_status("survey_done")).to include(moved_in)
      expect(EventRegistration.scholarship_status("agreed")).to include(moved_in)
      expect(EventRegistration.scholarship_status("no")).not_to include(moved_in)
    end
  end

  describe "#over_allocated? / #over_allocation_cents" do
    let(:event) { create(:event, cost_cents: 1_000) }
    let(:reg) { create(:event_registration, event: event) }

    def pay(cents)
      create(:allocation, source: create(:payment, amount_cents: cents, amount_cents_remaining: cents),
                          allocatable: reg, amount: cents)
    end

    it "is not over-allocated when allocations are within the cost" do
      pay(600)
      expect(reg).not_to be_over_allocated
      expect(reg.over_allocation_cents).to eq(0)
    end

    it "flags the overage when allocations exceed the cost" do
      pay(1_000)
      event.update_columns(cost_cents: 600)
      expect(reg.reload).to be_over_allocated
      expect(reg.over_allocation_cents).to eq(400)
    end
  end

  describe "#ce_over_allocation_cents" do
    let(:person) { create(:person) }
    let(:event) { create(:event, ce_hours_offered: 6, ce_hours_cost_cents: 15_000) }
    let(:reg) { create(:event_registration, event: event, registrant: person) }
    let!(:ce) do
      create(:continuing_education_registration, event_registration: reg,
        professional_license: create(:professional_license, person: person), hours: 6, cost_cents: 15_000)
    end

    it "sums the overage across CE registrations" do
      create(:allocation, allocatable: ce, amount: 15_000,
        source: create(:payment, person: person, amount_cents: 15_000, amount_cents_remaining: nil))
      ce.update_columns(cost_cents: 10_000)
      expect(reg.reload.ce_over_allocation_cents).to eq(5_000)
    end

    it "is zero when no CE registration is over-allocated" do
      expect(reg.ce_over_allocation_cents).to eq(0)
    end
  end

  describe "payment and scholarship scopes" do
    let(:event) { create(:event, cost_cents: 1000) }
    let(:paid_reg) { create(:event_registration, event: event) }
    let(:unpaid_reg) { create(:event_registration, event: event) }
    let(:scholarship_reg) { create(:event_registration, event: event) }
    let(:incomplete_scholarship_reg) { create(:event_registration, event: event) }

    before do
      create(:allocation, source: create(:payment, amount_cents: 1000, amount_cents_remaining: 1000),
                          allocatable: paid_reg, amount: 1000)
      create(:allocation, source: create(:payment, amount_cents: 400, amount_cents_remaining: 400),
                          allocatable: unpaid_reg, amount: 400)
      completed = create(:scholarship, recipient: scholarship_reg.registrant, tasks_completed: true, amount_cents: 1000)
      create(:allocation, source: completed, allocatable: scholarship_reg, amount: 1000)
      incomplete = create(:scholarship, recipient: incomplete_scholarship_reg.registrant, tasks_completed: false, amount_cents: 1000)
      create(:allocation, source: incomplete, allocatable: incomplete_scholarship_reg, amount: 0)
    end

    describe ".paid_in_full" do
      it "returns registrations whose allocations cover the cost" do
        results = EventRegistration.paid_in_full
        expect(results).to include(paid_reg, scholarship_reg)
        expect(results).not_to include(unpaid_reg)
      end
    end

    describe ".not_paid_in_full" do
      it "returns registrations still owing money" do
        results = EventRegistration.not_paid_in_full
        expect(results).to include(unpaid_reg)
        expect(results).not_to include(paid_reg, scholarship_reg)
      end
    end

    describe "payment-status scopes for a transferred-in reg" do
      let(:new_event) { create(:event, cost_cents: 5000) }

      it "reads a transferred-in reg's paid status from its source, not its own event" do
        # The new event costs $50 and the transfer holds no allocations, but its
        # paid-in-full source means it belongs in .paid_in_full, not .not_paid_in_full.
        from_paid = create(:event_registration, event: new_event, registrant: paid_reg.registrant,
          transferred_from_registration: paid_reg)
        from_unpaid = create(:event_registration, event: new_event, registrant: unpaid_reg.registrant,
          transferred_from_registration: unpaid_reg)

        expect(EventRegistration.paid_in_full).to include(from_paid)
        expect(EventRegistration.paid_in_full).not_to include(from_unpaid)
        expect(EventRegistration.not_paid_in_full).to include(from_unpaid)
        expect(EventRegistration.not_paid_in_full).not_to include(from_paid)
      end
    end

    describe ".with_scholarship" do
      it "returns only registrations funded by a scholarship" do
        results = EventRegistration.with_scholarship
        expect(results).to include(scholarship_reg, incomplete_scholarship_reg)
        expect(results).not_to include(paid_reg, unpaid_reg)
      end
    end

    describe ".without_scholarship" do
      it "returns only registrations with no scholarship" do
        results = EventRegistration.without_scholarship
        expect(results).to include(paid_reg, unpaid_reg)
        expect(results).not_to include(scholarship_reg, incomplete_scholarship_reg)
      end
    end

    describe ".scholarship_tasks_completed" do
      it "returns recipients whose scholarship tasks are complete" do
        results = EventRegistration.scholarship_tasks_completed
        expect(results).to include(scholarship_reg)
        expect(results).not_to include(incomplete_scholarship_reg, paid_reg, unpaid_reg)
      end
    end

    describe ".scholarship_tasks_incomplete" do
      it "returns recipients whose scholarship tasks are not complete" do
        results = EventRegistration.scholarship_tasks_incomplete
        expect(results).to include(incomplete_scholarship_reg)
        expect(results).not_to include(scholarship_reg, paid_reg, unpaid_reg)
      end
    end

    describe ".scholarship_status" do
      it "maps 'yes' to all recipients" do
        expect(EventRegistration.scholarship_status("yes")).to include(scholarship_reg, incomplete_scholarship_reg)
        expect(EventRegistration.scholarship_status("yes")).not_to include(paid_reg, unpaid_reg)
      end

      it "maps 'no' to registrations without a scholarship" do
        expect(EventRegistration.scholarship_status("no")).to include(paid_reg, unpaid_reg)
        expect(EventRegistration.scholarship_status("no")).not_to include(scholarship_reg, incomplete_scholarship_reg)
      end

      it "maps 'complete' to completed-task recipients" do
        expect(EventRegistration.scholarship_status("complete")).to include(scholarship_reg)
        expect(EventRegistration.scholarship_status("complete")).not_to include(incomplete_scholarship_reg)
      end

      it "maps 'incomplete' to incomplete-task recipients" do
        expect(EventRegistration.scholarship_status("incomplete")).to include(incomplete_scholarship_reg)
        expect(EventRegistration.scholarship_status("incomplete")).not_to include(scholarship_reg)
      end

      it "returns an unfiltered relation for unknown values" do
        expect(EventRegistration.scholarship_status("bogus")).to include(scholarship_reg, incomplete_scholarship_reg, paid_reg, unpaid_reg)
      end
    end

    describe ".payment_status" do
      it "maps 'paid' to paid_in_full" do
        expect(EventRegistration.payment_status("paid")).to include(paid_reg)
        expect(EventRegistration.payment_status("paid")).not_to include(unpaid_reg)
      end

      it "maps 'unpaid' to not_paid_in_full" do
        expect(EventRegistration.payment_status("unpaid")).to include(unpaid_reg)
        expect(EventRegistration.payment_status("unpaid")).not_to include(paid_reg)
      end

      it "returns an unfiltered relation for unknown values" do
        expect(EventRegistration.payment_status("bogus")).to include(paid_reg, unpaid_reg)
      end
    end

    describe ".funder" do
      let(:funded_reg) { create(:event_registration, event: event) }

      before do
        funded = create(:scholarship, recipient: funded_reg.registrant, grant: create(:grant), amount_cents: 1000)
        create(:allocation, source: funded, allocatable: funded_reg, amount: 1000)
      end

      it "maps 'awbw' to recipients of grant-less (org-subsidized) scholarships" do
        results = EventRegistration.funder("awbw")
        expect(results).to include(scholarship_reg, incomplete_scholarship_reg)
        expect(results).not_to include(funded_reg, paid_reg, unpaid_reg)
      end

      it "maps 'external' to recipients of grant-funded scholarships" do
        results = EventRegistration.funder("external")
        expect(results).to include(funded_reg)
        expect(results).not_to include(scholarship_reg, incomplete_scholarship_reg, paid_reg, unpaid_reg)
      end

      it "counts a grant AWBW funded itself as org-subsidized ('awbw'), not external" do
        # Matches EventDashboard's funded/unfunded split: self-funding is subsidy.
        awbw = create(:organization, name: "A Window Between Worlds")
        self_funded_reg = create(:event_registration, event: event)
        subsidy = create(:scholarship, recipient: self_funded_reg.registrant, grant: create(:grant, funder: awbw), amount_cents: 1000)
        create(:allocation, source: subsidy, allocatable: self_funded_reg, amount: 1000)

        expect(EventRegistration.funder("awbw")).to include(self_funded_reg)
        expect(EventRegistration.funder("external")).not_to include(self_funded_reg)
      end

      it "returns an unfiltered relation for unknown values" do
        expect(EventRegistration.funder("bogus")).to include(funded_reg, scholarship_reg, paid_reg, unpaid_reg)
      end
    end

    describe ".ce_status" do
      let(:ce_cost) { 15_000 }
      # Known license, fully paid (certificate not yet issued).
      let!(:paid_ce) do
        create(:event_registration, event: event).tap do |r|
          cer = create(:continuing_education_registration, event_registration: r, cost_cents: ce_cost)
          create(:allocation, source: create(:payment, amount_cents: ce_cost, amount_cents_remaining: ce_cost),
                              allocatable: cer, amount: ce_cost)
        end
      end
      # Known license, unpaid.
      let!(:requested_ce) do
        create(:event_registration, event: event).tap do |r|
          create(:continuing_education_registration, event_registration: r, cost_cents: ce_cost)
        end
      end
      # CE registration sitting on a placeholder (numberless) license.
      let!(:needs_license_ce) do
        create(:event_registration, event: event).tap do |r|
          license = create(:professional_license, :placeholder, person: r.registrant)
          create(:continuing_education_registration, event_registration: r, professional_license: license, cost_cents: ce_cost)
        end
      end
      # Certificate delivered.
      let!(:issued_ce) do
        create(:event_registration, event: event).tap do |r|
          create(:continuing_education_registration, event_registration: r, cost_cents: ce_cost, certificate_sent_at: Time.current)
        end
      end
      # Denied by an admin, payment aside.
      let!(:denied_ce) do
        create(:event_registration, event: event).tap do |r|
          create(:continuing_education_registration, :denied, event_registration: r, cost_cents: ce_cost)
        end
      end
      let!(:no_ce) { create(:event_registration, event: event) }

      it "maps 'registered' to everyone signed up for CE, whatever its state" do
        results = EventRegistration.ce_status("registered")
        expect(results).to include(paid_ce, requested_ce, needs_license_ce, issued_ce)
        expect(results).not_to include(no_ce)
      end

      it "maps 'needs_license' to CE on a placeholder license" do
        results = EventRegistration.ce_status("needs_license")
        expect(results).to include(needs_license_ce)
        expect(results).not_to include(paid_ce, requested_ce, no_ce)
      end

      it "maps 'paid' to fully paid CE registrations" do
        results = EventRegistration.ce_status("paid")
        expect(results).to include(paid_ce)
        expect(results).not_to include(requested_ce, no_ce)
      end

      it "maps 'requested' to unpaid CE that still counts" do
        results = EventRegistration.ce_status("requested")
        expect(results).to include(requested_ce, needs_license_ce)
        expect(results).not_to include(paid_ce, no_ce, denied_ce)
      end

      context "once the CE payment deadline passes" do
        before { event.update!(ce_payment_due_deadline: 1.day.ago) }

        it "maps 'lapsed' to approved CE still unpaid" do
          results = EventRegistration.ce_status("lapsed")
          expect(results).to include(requested_ce, needs_license_ce)
          expect(results).not_to include(paid_ce, denied_ce, no_ce)
        end

        it "leaves lapsed CE out of 'requested' but in 'not_paid'" do
          expect(EventRegistration.ce_status("requested")).not_to include(requested_ce)
          expect(EventRegistration.ce_status("not_paid")).to include(requested_ce)
        end
      end

      it "maps 'lapsed' to nothing before the CE payment deadline" do
        expect(EventRegistration.ce_status("lapsed")).to be_empty
      end

      it "maps 'not_paid' to CE registrations not yet paid" do
        results = EventRegistration.ce_status("not_paid")
        expect(results).to include(requested_ce, needs_license_ce)
        expect(results).not_to include(paid_ce, no_ce)
      end

      it "maps 'approved' to every CE registration an admin hasn't denied" do
        results = EventRegistration.ce_status("approved")
        expect(results).to include(paid_ce, requested_ce)
        expect(results).not_to include(denied_ce, no_ce)
      end

      it "maps 'denied' to CE registrations an admin has denied" do
        results = EventRegistration.ce_status("denied")
        expect(results).to include(denied_ce)
        expect(results).not_to include(paid_ce, requested_ce, no_ce)
      end

      it "maps 'issued' to CE registrations with a delivered certificate" do
        results = EventRegistration.ce_status("issued")
        expect(results).to include(issued_ce)
        expect(results).not_to include(requested_ce, no_ce)
      end

      it "maps 'not_issued' to CE registrations without a delivered certificate" do
        results = EventRegistration.ce_status("not_issued")
        expect(results).to include(paid_ce, requested_ce)
        expect(results).not_to include(issued_ce, no_ce)
      end

      it "maps 'none' to registrations that never signed up for CE" do
        results = EventRegistration.ce_status(EventRegistration::NO_CE)
        expect(results).to include(no_ce)
        expect(results).not_to include(paid_ce, requested_ce, needs_license_ce, issued_ce, denied_ce)
      end

      # The license join is an inner join, so this only holds because
      # professional_license_id is NOT NULL — every CE row has one.
      it "makes 'none' the exact complement of 'registered'" do
        all_ids = EventRegistration.where(event: event).ids
        registered = EventRegistration.where(event: event).ce_status("registered").ids
        none = EventRegistration.where(event: event).ce_status(EventRegistration::NO_CE).ids

        expect(registered & none).to be_empty
        expect((registered + none).sort).to eq(all_ids.sort)
      end

      it "returns an unfiltered relation for unknown values" do
        expect(EventRegistration.ce_status("bogus")).to include(paid_ce, requested_ce, no_ce)
      end
    end

    describe ".comment_status" do
      let!(:no_comment) { create(:event_registration, event: event) }
      let!(:commented) { create(:event_registration, event: event).tap { |r| create(:comment, commentable: r, body: "Hi") } }
      let!(:flagged) { create(:event_registration, event: event).tap { |r| create(:comment, commentable: r, body: "Flag", flagged: true) } }

      it "maps 'none' to registrations without comments" do
        results = EventRegistration.comment_status("none")
        expect(results).to include(no_comment)
        expect(results).not_to include(commented, flagged)
      end

      it "maps 'present' to registrations with any comment" do
        results = EventRegistration.comment_status("present")
        expect(results).to include(commented, flagged)
        expect(results).not_to include(no_comment)
      end

      it "maps 'flagged' to registrations with a flagged comment" do
        results = EventRegistration.comment_status("flagged")
        expect(results).to include(flagged)
        expect(results).not_to include(no_comment, commented)
      end

      it "returns an unfiltered relation for unknown values" do
        expect(EventRegistration.comment_status("bogus")).to include(no_comment, commented, flagged)
      end
    end

    describe ".account_status" do
      # The person factory auto-builds a confirmed user, so each case sets the
      # registrant's account state explicitly (user: nil for no account).
      let!(:none_reg) { create(:event_registration, event: event, registrant: create(:person, user: nil)) }
      let!(:confirmed_reg) do
        user = create(:user, confirmed_at: Time.current)
        AccountRoles.grant!(user, :basic)
        create(:event_registration, event: event, registrant: create(:person, user: user))
      end
      let!(:invited_reg) do
        user = create(:user, confirmed_at: nil)
        AccountRoles.grant!(user, :basic)
        create(:event_registration, event: event, registrant: create(:person, user: user))
      end
      let!(:not_invited_reg) { create(:event_registration, event: event, registrant: create(:person, user: create(:user, :no_basic, confirmed_at: Time.current))) }

      it "maps 'none' to registrants without an account" do
        results = EventRegistration.account_status("none")
        expect(results).to include(none_reg)
        expect(results).not_to include(confirmed_reg, invited_reg, not_invited_reg)
      end

      it "maps 'confirmed' to basic accounts that confirmed their email" do
        results = EventRegistration.account_status("confirmed")
        expect(results).to include(confirmed_reg)
        expect(results).not_to include(none_reg, invited_reg, not_invited_reg)
      end

      it "maps 'invited' to basic accounts that haven't confirmed yet" do
        results = EventRegistration.account_status("invited")
        expect(results).to include(invited_reg)
        expect(results).not_to include(none_reg, confirmed_reg, not_invited_reg)
      end

      it "maps 'not_invited' to everyone without basic (no account or never invited)" do
        results = EventRegistration.account_status("not_invited")
        expect(results).to include(none_reg, not_invited_reg)
        expect(results).not_to include(confirmed_reg, invited_reg)
      end

      it "returns an unfiltered relation for unknown values" do
        expect(EventRegistration.account_status("bogus")).to include(none_reg, confirmed_reg, invited_reg, not_invited_reg)
      end

      it "does not treat a super user without basic access as invited" do
        super_user = create(:user, :no_basic, super_user: true, confirmed_at: nil)
        super_reg = create(:event_registration, event: event, registrant: create(:person, user: super_user))

        expect(EventRegistration.account_status("invited")).not_to include(super_reg)
        expect(EventRegistration.account_status("not_invited")).to include(super_reg)
      end
    end
  end

  describe "#scholarship?" do
    it "returns true when registration has a scholarship" do
      reg = create(:event_registration)
      scholarship = create(:scholarship, tasks_completed: true, amount_cents: 1099)
      create(:allocation, source: scholarship, allocatable: reg, amount: 1099)
      expect(reg).to be_scholarship
    end

    it "returns false when registration has only regular payments" do
      reg = create(:event_registration)
      payment = create(:payment, person: reg.registrant, amount_cents: 1099, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 1099)
      expect(reg).not_to be_scholarship
    end

    it "returns false when registration has no scholarships" do
      reg = create(:event_registration)
      expect(reg).not_to be_scholarship
    end
  end

  describe "#registration_subject_noun" do
    it "returns the scholarship phrase when a scholarship was requested" do
      reg = create(:event_registration, scholarship_requested: true)
      expect(reg.registration_subject_noun).to eq("event scholarship registration")
    end

    it "returns the plain phrase when no scholarship was requested" do
      reg = create(:event_registration, scholarship_requested: false)
      expect(reg.registration_subject_noun).to eq("event registration")
    end
  end

  describe "#scholarship_tasks_met?" do
    it "returns true when no scholarship exists" do
      reg = create(:event_registration)
      expect(reg.scholarship_tasks_met?).to be true
    end

    it "returns false when scholarship exists but tasks not completed" do
      reg = create(:event_registration)
      scholarship = create(:scholarship, tasks_completed: false, amount_cents: 1099)
      create(:allocation, source: scholarship, allocatable: reg, amount: 1099)
      expect(reg.scholarship_tasks_met?).to be false
    end

    it "returns true when scholarship exists and tasks completed" do
      reg = create(:event_registration)
      scholarship = create(:scholarship, tasks_completed: true, amount_cents: 1099)
      create(:allocation, source: scholarship, allocatable: reg, amount: 1099)
      expect(reg.scholarship_tasks_met?).to be true
    end

    it "ignores a declined award, which carries no tasks" do
      reg = create(:event_registration)
      scholarship = create(:scholarship, recipient: reg.registrant, tasks_completed: false, amount_cents: 1099)
      create(:allocation, source: scholarship, allocatable: reg, amount: 1099)
      scholarship.reload.decline_agreement!("Timing no longer works")

      expect(reg.reload.scholarship_tasks_met?).to be true
      expect(reg.scholarship_declined?).to be true
    end
  end

  describe "#certificate_available?" do
    let(:ended_event) { create(:event, start_date: 3.days.ago, end_date: 2.days.ago) }

    it "is false before attendance is recorded" do
      reg = create(:event_registration, event: ended_event, status: "registered")
      expect(reg.certificate_available?).to be false
    end

    it "is true once an ended training is attended with no scholarship" do
      reg = create(:event_registration, event: ended_event, status: "attended")
      expect(reg.certificate_available?).to be true
    end

    it "is true once an admin marks the certificate issued, even without attendance" do
      reg = create(:event_registration, event: create(:event, start_date: 2.days.from_now, end_date: 3.days.from_now), status: "registered")
      reg.mark_certificate_issued!(true)
      expect(reg.reload.certificate_available?).to be true
    end
  end

  describe "#remaining_cost_without" do
    let(:event) { create(:event, cost_cents: 10_000) }
    let(:reg) { create(:event_registration, event: event) }
    let(:scholarship) { create(:scholarship, recipient: reg.registrant, amount_cents: 5_000) }

    before { create(:allocation, source: scholarship, allocatable: reg, amount: 5_000) }

    it "adds the source's allocation back onto the balance" do
      expect(reg.reload.remaining_cost).to eq(5_000)
      expect(reg.remaining_cost_without(scholarship)).to eq(10_000)
    end

    it "leaves the other allocations in place" do
      create(:allocation, source: create(:payment, amount_cents: 5_000, amount_cents_remaining: 5_000),
                          allocatable: reg, amount: 5_000)

      expect(reg.reload.remaining_cost).to eq(0)
      expect(reg.remaining_cost_without(scholarship)).to eq(5_000)
    end
  end

  describe "#scholarship_awarded?" do
    it "is false with no scholarship" do
      expect(create(:event_registration).scholarship_awarded?).to be false
    end

    it "is false while the scholarship exists but the agreement is unsigned" do
      reg = create(:event_registration)
      scholarship = create(:scholarship, amount_cents: 1099)
      create(:allocation, source: scholarship, allocatable: reg, amount: 1099)
      expect(reg.scholarship_awarded?).to be false
    end

    it "is true once the agreement is signed" do
      reg = create(:event_registration)
      scholarship = create(:scholarship, amount_cents: 1099, agreement_signed: true)
      create(:allocation, source: scholarship, allocatable: reg, amount: 1099)
      expect(reg.scholarship_awarded?).to be true
    end

    it "skips a declined award alongside a signed one" do
      reg = create(:event_registration)
      # Decline first: it zeroes the allocation, freeing the cost for the signed award.
      declined = create(:scholarship, recipient: reg.registrant, amount_cents: 500)
      create(:allocation, source: declined, allocatable: reg, amount: 500)
      declined.reload.decline_agreement!("Timing no longer works")
      signed = create(:scholarship, recipient: reg.registrant, amount_cents: 1099, agreement_signed: true)
      create(:allocation, source: signed, allocatable: reg.reload, amount: 1099)

      expect(reg.reload.scholarship_awarded?).to be true
    end
  end

  describe "#scholarship_declined?" do
    let(:reg) { create(:event_registration) }

    def award(amount)
      scholarship = create(:scholarship, recipient: reg.registrant, amount_cents: amount)
      create(:allocation, source: scholarship, allocatable: reg.reload, amount: amount)
      scholarship
    end

    it "is false with no scholarship" do
      expect(reg.scholarship_declined?).to be false
    end

    it "is false when a newer award follows a decline" do
      award(500).reload.decline_agreement!("Timing no longer works")
      award(500)

      expect(reg.reload.scholarship_declined?).to be false
    end

    it "is true when the newest award is declined, even with an older live one" do
      award(500)
      award(500).reload.decline_agreement!("Timing no longer works")

      expect(reg.reload.scholarship_declined?).to be true
    end
  end

  describe "#joinable?" do
    # Freeze the clock so the join-window boundary cases (events placed exactly
    # 1 minute inside the 30-minute buffer) can't flake on wall-clock drift.
    before { freeze_time }

    let(:event) { create(:event, cost_cents: 1099, start_date: 1.hour.ago, end_date: 1.hour.from_now) }
    let(:user) { create(:user, :with_person) }

    it "returns true for active, paid, non-scholarship registration" do
      reg = create(:event_registration, event: event, registrant: user.person)
      payment = create(:payment, person: user.person, amount_cents: 1099, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 1099)
      expect(reg).to be_joinable
    end

    it "returns false when not active" do
      reg = create(:event_registration, event: event, registrant: user.person, status: "cancelled")
      payment = create(:payment, person: user.person, amount_cents: 1099, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 1099)
      expect(reg).not_to be_joinable
    end

    it "returns false when not paid" do
      reg = create(:event_registration, event: event, registrant: user.person)
      expect(reg).not_to be_joinable
    end

    it "returns true for scholarship covering full cost regardless of tasks status" do
      reg = create(:event_registration, event: event, registrant: user.person)
      scholarship = create(:scholarship, tasks_completed: false, amount_cents: 1099)
      create(:allocation, source: scholarship, allocatable: reg, amount: 1099)
      expect(reg).to be_joinable
    end

    it "returns true for scholarship with tasks completed" do
      reg = create(:event_registration, event: event, registrant: user.person)
      scholarship = create(:scholarship, tasks_completed: true, amount_cents: 1099)
      create(:allocation, source: scholarship, allocatable: reg, amount: 1099)
      expect(reg).to be_joinable
    end

    it "returns true for free event with active registration" do
      free_event = create(:event, cost_cents: 0, start_date: 1.hour.ago, end_date: 1.hour.from_now)
      reg = create(:event_registration, event: free_event, registrant: user.person)
      expect(reg).to be_joinable
    end

    it "returns false when the event has not entered the join window yet" do
      upcoming = create(:event, cost_cents: 0, start_date: 31.minutes.from_now, end_date: 2.hours.from_now)
      reg = create(:event_registration, event: upcoming, registrant: user.person)
      expect(reg).not_to be_joinable
    end

    it "returns false once the event's join window has closed" do
      finished = create(:event, cost_cents: 0, start_date: 2.hours.ago, end_date: 31.minutes.ago)
      reg = create(:event_registration, event: finished, registrant: user.person)
      expect(reg).not_to be_joinable
    end

    it "returns true for partial scholarship + partial payment covering full cost" do
      reg = create(:event_registration, event: event, registrant: user.person)
      scholarship = create(:scholarship, tasks_completed: true, amount_cents: 500)
      create(:allocation, source: scholarship, allocatable: reg, amount: 500)
      payment = create(:payment, person: user.person, amount_cents: 599, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 599)
      expect(reg).to be_joinable
    end

    it "returns false for partial scholarship + partial payment not covering full cost" do
      reg = create(:event_registration, event: event, registrant: user.person)
      scholarship = create(:scholarship, tasks_completed: true, amount_cents: 500)
      create(:allocation, source: scholarship, allocatable: reg, amount: 500)
      payment = create(:payment, person: user.person, amount_cents: 100, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 100)
      expect(reg).not_to be_joinable
    end

    it "returns true for an unpaid registration flagged intends_to_pay" do
      reg = create(:event_registration, event: event, registrant: user.person, intends_to_pay: true)
      expect(reg).not_to be_paid_in_full
      expect(reg).to be_joinable
    end

    it "returns false for an unpaid, cancelled registration even when intends_to_pay" do
      reg = create(:event_registration, event: event, registrant: user.person, status: "cancelled", intends_to_pay: true)
      expect(reg).not_to be_joinable
    end
  end

  describe "#payment_access_granted?" do
    let(:event) { create(:event, cost_cents: 1099) }
    let(:user) { create(:user, :with_person) }

    it "is true when paid in full" do
      reg = create(:event_registration, event: event, registrant: user.person)
      payment = create(:payment, person: user.person, amount_cents: 1099, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 1099)
      expect(reg.payment_access_granted?).to be true
    end

    it "is true when unpaid but flagged intends_to_pay" do
      reg = create(:event_registration, event: event, registrant: user.person, intends_to_pay: true)
      expect(reg.payment_access_granted?).to be true
    end

    it "is false when unpaid and not flagged" do
      reg = create(:event_registration, event: event, registrant: user.person)
      expect(reg.payment_access_granted?).to be false
    end
  end

  describe "#videoconference_details_visible?" do
    let(:user) { create(:user, :with_person) }

    it "is true for a paid registrant when the event details are ungated" do
      event = create(:event, cost_cents: 1099, start_date: 6.days.from_now, end_date: 6.days.from_now + 2.hours)
      reg = create(:event_registration, event: event, registrant: user.person, intends_to_pay: true)
      expect(reg.videoconference_details_visible?).to be true
    end

    it "is false while the event's videoconference callout drip date is still in the future" do
      event = create(:event, cost_cents: 1099, start_date: 8.days.from_now, end_date: 8.days.from_now + 2.hours)
      create(:registration_ticket_callout, event:, builtin_key: "videoconference",
        display_from: 2.days.from_now)
      reg = create(:event_registration, event: event, registrant: user.person, intends_to_pay: true)
      expect(reg.videoconference_details_visible?).to be false
    end

    it "is false when the registrant lacks payment access, even with the event details ungated" do
      event = create(:event, cost_cents: 1099, start_date: 6.days.from_now, end_date: 6.days.from_now + 2.hours)
      reg = create(:event_registration, event: event, registrant: user.person)
      expect(reg.videoconference_details_visible?).to be false
    end

    it "is true for a free event regardless of payment" do
      event = create(:event, cost_cents: 0, start_date: 6.days.from_now, end_date: 6.days.from_now + 2.hours)
      reg = create(:event_registration, event: event, registrant: user.person)
      expect(reg.videoconference_details_visible?).to be true
    end

    it "is visible immediately once paid when the callout has no drip date" do
      event = create(:event, cost_cents: 1099, start_date: 30.days.from_now, end_date: 30.days.from_now + 2.hours)
      create(:registration_ticket_callout, event:, builtin_key: "videoconference", display_from: nil)
      reg = create(:event_registration, event: event, registrant: user.person, intends_to_pay: true)
      expect(reg.videoconference_details_visible?).to be true
    end
  end

  describe "a transfer chain that keeps every stop (A → B → C)" do
    let(:person) { create(:person) }
    let(:a) { create(:event_registration, registrant: person, event: create(:event, cost_cents: 10_000), status: "transferred_out") }
    let(:b) { create(:event_registration, registrant: person, status: "transferred_out", transferred_from_registration: a) }
    let!(:c) { create(:event_registration, registrant: person, transferred_from_registration: b) }

    def pay(registration, cents)
      create(:allocation, allocatable: registration, amount: cents,
        source: create(:payment, person: person, amount_cents: cents, amount_cents_remaining: cents))
    end

    it "prices the latest stop at the first event and settles it with money on every stop" do
      pay(a, 3_000)
      pay(b, 3_000)

      expect(c.cost_cents).to eq(10_000)
      expect(c.allocations_sum).to eq(6_000)
    end

    it "points every earlier stop at the latest one" do
      expect(a.current_registration).to eq(c)
      expect(b.current_registration).to eq(c)
    end

    it "names the first stop as the origin" do
      expect(c.transfer_origin).to eq(a)
      expect(a.transfer_origin).to eq(a)
    end

    it "knows when a later transfer is recorded past the next stop" do
      expect(a).to be_onward_transfer_recorded
      expect(b).not_to be_onward_transfer_recorded
    end

    it "treats a stop sent back to an earlier one as settled, pointing at where they went" do
      sent_back = create(:event_registration, registrant: person, status: "transferred_out", returned_to_registration: c)

      expect(sent_back).not_to be_transfer_destination_pending
      expect(sent_back.current_registration).to eq(c)
      expect(sent_back.moved_to_registration).to eq(c)
    end

    it "filters the latest stop as paid or unpaid by money on every stop" do
      at_c = EventRegistration.where(event: c.event)
      pay(b, 4_000)
      expect(at_c.payment_status("unpaid")).to include(c)
      expect(at_c.payment_status("paid")).not_to include(c)

      pay(a, 6_000)
      expect(at_c.payment_status("paid")).to include(c)
      expect(at_c.payment_status("unpaid")).not_to include(c)
    end

    it "reads every earlier stop as paid once the latest stop settles the shared balance" do
      pay(a, 4_000)
      expect(EventRegistration.payment_status("unpaid")).to include(a, b)

      pay(c, 6_000)
      expect(b.reload).to be_paid_in_full
      expect(EventRegistration.payment_status("paid")).to include(a, b, c)
      expect(EventRegistration.payment_status("unpaid")).not_to include(a, b, c)
    end

    it "reads a stop sent back to an earlier registration by that registration's balance" do
      origin = create(:event_registration, registrant: create(:person), event: create(:event, cost_cents: 5_000))
      sent_back = create(:event_registration, registrant: origin.registrant, status: "transferred_out",
        returned_to_registration: origin)
      pay(origin, 5_000)

      expect(sent_back.reload).to be_paid_in_full
      expect(EventRegistration.payment_status("paid")).to include(sent_back)
    end

    it "filters the latest stop as intending to pay when the first stop said so" do
      a.update_columns(intends_to_pay: true)

      expect(EventRegistration.payment_status("intends_to_pay")).to include(c)
    end

    it "finds registration-form answers given at the first stop" do
      form = create(:form)
      create(:event_form, :registration, event: a.event, form: form)
      create(:form_submission, person: person, form: form, event: a.event)

      expect(c.form_answers_registration).to eq(a)
    end
  end

  describe ".payment_status scope" do
    let(:event) { create(:event, cost_cents: 1099) }
    let(:user) { create(:user, :with_person) }

    it "filters to registrations flagged intends_to_pay" do
      intends = create(:event_registration, event: event, registrant: user.person, intends_to_pay: true)
      create(:event_registration, event: event, registrant: create(:person))
      expect(EventRegistration.payment_status("intends_to_pay")).to contain_exactly(intends)
    end
  end

  describe ".event_type with a comma-separated mix of kinds" do
    it "matches registrations at events of any listed kind" do
      live = create(:event_registration, event: create(:event, facilitator_training: true, on_demand: false))
      on_demand = create(:event_registration, event: create(:event, facilitator_training: true, on_demand: true))
      other = create(:event_registration, event: create(:event, facilitator_training: false))

      matched = EventRegistration.event_type("live,other")
      expect(matched).to include(live, other)
      expect(matched).not_to include(on_demand)
    end
  end

  describe ".linked_organization" do
    it "matches registrations linked to the organization, or to none" do
      organization = create(:organization)
      linked = create(:event_registration)
      create(:event_registration_organization, event_registration: linked, organization: organization)
      other = create(:event_registration)
      create(:event_registration_organization, event_registration: other)
      unlinked = create(:event_registration)

      expect(EventRegistration.linked_organization(organization.id)).to contain_exactly(linked)
      none = EventRegistration.linked_organization(EventRegistration::NO_ORGANIZATION)
      expect(none).to include(unlinked)
      expect(none).not_to include(linked, other)
    end
  end

  describe ".organization_status scope" do
    let(:event) { create(:event) }

    it "filters linked / unlinked by organization link presence" do
      linked = create(:event_registration, event: event)
      create(:event_registration_organization, event_registration: linked)
      unlinked = create(:event_registration, event: event)

      expect(EventRegistration.organization_linking_status("linked", event)).to contain_exactly(linked)
      expect(EventRegistration.organization_linking_status("unlinked", event)).to contain_exactly(unlinked)
    end

    it "filters pending: a submitted organization name with nothing linked yet" do
      form = create(:form)
      create(:event_form, :registration, event: event, form: form)
      field = create(:form_field, form: form, field_identifier: "organization_name")

      pending = create(:event_registration, event: event)
      pending_submission = create(:form_submission, person: pending.registrant, form: form, event: event)
      create(:form_answer, form_submission: pending_submission, form_field: field, submitted_answer: "Unlisted Org")

      linked = create(:event_registration, event: event)
      linked_submission = create(:form_submission, person: linked.registrant, form: form, event: event)
      create(:form_answer, form_submission: linked_submission, form_field: field, submitted_answer: "Linked Org")
      create(:event_registration_organization, event_registration: linked)

      create(:event_registration, event: event)

      expect(EventRegistration.organization_linking_status("pending", event)).to contain_exactly(pending)
    end

    it "filters none: no organization name submitted and nothing linked" do
      form = create(:form)
      create(:event_form, :registration, event: event, form: form, event: event)
      field = create(:form_field, form: form, field_identifier: "organization_name")

      pending = create(:event_registration, event: event)
      pending_submission = create(:form_submission, person: pending.registrant, form: form, event: event)
      create(:form_answer, form_submission: pending_submission, form_field: field, submitted_answer: "Unlisted Org")

      linked = create(:event_registration, event: event)
      create(:event_registration_organization, event_registration: linked)

      no_answer = create(:event_registration, event: event)

      expect(EventRegistration.organization_linking_status("none", event)).to contain_exactly(no_answer)
    end

    it "ignores an organization name submitted for another event on the shared form" do
      form = create(:form)
      other_event = create(:event)
      [ event, other_event ].each { |e| create(:event_form, :registration, event: e, form: form) }
      field = create(:form_field, form: form, field_identifier: "organization_name")
      registration = create(:event_registration, event: event)
      other_submission = create(:form_submission, person: registration.registrant, form: form, event: other_event)
      create(:form_answer, form_submission: other_submission, form_field: field, submitted_answer: "Other Event Org")

      expect(EventRegistration.organization_linking_status("pending", event)).to be_empty
      expect(EventRegistration.organization_linking_status("none", event)).to contain_exactly(registration)
    end

    it "treats every unlinked registration as none when the form has no organization field" do
      create(:event_form, :registration, event: event, form: create(:form))
      linked = create(:event_registration, event: event)
      create(:event_registration_organization, event_registration: linked)
      no_answer = create(:event_registration, event: event)

      expect(EventRegistration.organization_linking_status("none", event)).to contain_exactly(no_answer)
      expect(EventRegistration.organization_linking_status("pending", event)).to be_empty
    end
  end

  describe "#paid_in_full?" do
    let(:event) { create(:event, cost_cents: 1000) }
    let(:user) { create(:user, :with_person) }

    it "returns true when event is free" do
      free_event = create(:event, cost_cents: 0)
      reg = create(:event_registration, event: free_event, registrant: user.person)
      expect(reg).to be_paid_in_full
    end

    it "returns true when scholarship allocation covers the cost" do
      reg = create(:event_registration, event: event, registrant: user.person)
      scholarship = create(:scholarship, tasks_completed: true, amount_cents: 1000)
      create(:allocation, source: scholarship, allocatable: reg, amount: 1000)
      expect(reg).to be_paid_in_full
    end

    it "returns true when allocations cover cost" do
      reg = create(:event_registration, event: event, registrant: user.person)
      payment = create(:payment, person: user.person, amount_cents: 1000, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 1000)
      expect(reg).to be_paid_in_full
    end

    it "returns false when allocations are insufficient" do
      reg = create(:event_registration, event: event, registrant: user.person)
      payment = create(:payment, person: user.person, amount_cents: 500, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 500)
      expect(reg).not_to be_paid_in_full
    end
  end

  describe "#partially_paid?" do
    let(:event) { create(:event, cost_cents: 1000) }
    let(:user) { create(:user, :with_person) }

    it "returns false when nothing has been paid" do
      reg = create(:event_registration, event: event, registrant: user.person)
      expect(reg).not_to be_partially_paid
    end

    it "returns true when a payment covers some but not all of the cost" do
      reg = create(:event_registration, event: event, registrant: user.person)
      payment = create(:payment, person: user.person, amount_cents: 500, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 500)
      expect(reg).to be_partially_paid
    end

    it "returns false when only a scholarship covers part of the cost" do
      reg = create(:event_registration, event: event, registrant: user.person)
      scholarship = create(:scholarship, tasks_completed: true, amount_cents: 500)
      create(:allocation, source: scholarship, allocatable: reg, amount: 500)
      expect(reg).not_to be_partially_paid
    end

    it "returns false when paid in full" do
      reg = create(:event_registration, event: event, registrant: user.person)
      payment = create(:payment, person: user.person, amount_cents: 1000, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 1000)
      expect(reg).not_to be_partially_paid
    end

    it "returns false when the event is free" do
      free_event = create(:event, cost_cents: 0)
      reg = create(:event_registration, event: free_event, registrant: user.person)
      expect(reg).not_to be_partially_paid
    end
  end

  describe "#discounted?" do
    let(:event) { create(:event, cost_cents: 1000) }
    let(:user) { create(:user, :with_person) }

    it "returns true when a discount allocation exists" do
      reg = create(:event_registration, event: event, registrant: user.person)
      discount = Discount.create!(amount_cents: 400)
      create(:allocation, source: discount, allocatable: reg, amount: 400)
      expect(reg).to be_discounted
    end

    it "returns false when only a payment covers part of the cost" do
      reg = create(:event_registration, event: event, registrant: user.person)
      payment = create(:payment, person: user.person, amount_cents: 400, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 400)
      expect(reg).not_to be_discounted
    end
  end

  describe "continuing education" do
    let(:reg) { create(:event_registration) }

    def add_ce(number: "LIC-123", hours: 4, cost_cents: 15_000)
      license = create(:professional_license, person: reg.registrant, number: number)
      create(:continuing_education_registration, event_registration: reg, professional_license: license, hours: hours, cost_cents: cost_cents)
    end

    describe "#ce_amount_owed_cents" do
      it "sums the cost across the registration's CE registrations" do
        add_ce(cost_cents: 10_000)
        expect(reg.ce_amount_owed_cents).to eq(10_000)
      end

      it "is zero when no CE is requested" do
        expect(reg.ce_amount_owed_cents).to eq(0)
      end
    end

    describe "#ce_registered?" do
      it "is true only once a CE registration exists" do
        expect(reg).not_to be_ce_registered
        add_ce
        expect(reg.reload).to be_ce_registered
      end
    end

    describe "#ce_license_provided?" do
      it "is true only when every CE registration has a known license number" do
        add_ce(number: "LIC-123")
        expect(reg.reload).to be_ce_license_provided
      end

      it "is false when a CE registration sits on a placeholder license" do
        add_ce(number: nil)
        expect(reg.reload).not_to be_ce_license_provided
      end
    end

    describe "#ce_amount_due_cents" do
      it "is the cost not yet covered by payments, floored at zero" do
        cer = add_ce(cost_cents: 15_000)
        expect(reg.ce_amount_due_cents).to eq(15_000)

        payment = create(:payment, person: reg.registrant, amount_cents: 6_000, amount_cents_remaining: nil)
        create(:allocation, source: payment, allocatable: cer, amount: 6_000)
        expect(reg.reload.ce_amount_due_cents).to eq(9_000)
      end

      it "is zero once fully paid" do
        cer = add_ce(cost_cents: 15_000)
        payment = create(:payment, person: reg.registrant, amount_cents: 15_000, amount_cents_remaining: nil)
        create(:allocation, source: payment, allocatable: cer, amount: 15_000)
        expect(reg.reload.ce_amount_due_cents).to eq(0)
      end
    end

    describe "#ce_intends_to_pay?" do
      it "is true while a CE balance is due and the CE intends to pay" do
        cer = add_ce
        expect(reg.reload).not_to be_ce_intends_to_pay
        cer.update!(intends_to_pay: true)
        expect(reg.reload).to be_ce_intends_to_pay
      end
    end

    describe "#ce_certificate_available?" do
      it "is true once every CE registration's certificate is available" do
        cer = add_ce
        expect(reg.reload).not_to be_ce_certificate_available
        cer.mark_certificate_sent!
        expect(reg.reload).to be_ce_certificate_available
      end
    end

    describe "#ce_certificate_issued?" do
      it "is true only once every CE registration's certificate is sent" do
        cer = add_ce
        expect(reg.reload).not_to be_ce_certificate_issued
        cer.mark_certificate_sent!
        expect(reg.reload).to be_ce_certificate_issued
      end
    end
  end

  describe '.search_by_params' do
    let(:person_alice) { create(:person, first_name: 'Alice', last_name: 'Smith') }
    let(:person_bob) { create(:person, first_name: 'Bob', last_name: 'Jones') }
    let(:event_art) { create(:event, title: 'Art Workshop') }
    let(:event_music) { create(:event, title: 'Music Session') }

    let!(:reg_alice_art) { create(:event_registration, registrant: person_alice, event: event_art) }
    let!(:reg_bob_music) { create(:event_registration, registrant: person_bob, event: event_music) }

    it 'returns all when no params' do
      results = EventRegistration.search_by_params({})
      expect(results).to include(reg_alice_art, reg_bob_music)
    end

    it 'filters by registrant_id' do
      results = EventRegistration.search_by_params(registrant_id: person_alice.id)
      expect(results).to include(reg_alice_art)
      expect(results).not_to include(reg_bob_music)
    end

    it 'filters by event_id' do
      results = EventRegistration.search_by_params(event_id: event_music.id)
      expect(results).to include(reg_bob_music)
      expect(results).not_to include(reg_alice_art)
    end

    it 'chains registrant_id and event_id filters' do
      results = EventRegistration.search_by_params(registrant_id: person_alice.id, event_id: event_art.id)
      expect(results).to include(reg_alice_art)
      expect(results).not_to include(reg_bob_music)
    end

    it 'filters by organization_id via event_registration_organizations' do
      organization = create(:organization)
      create(:event_registration_organization, event_registration: reg_alice_art, organization: organization)

      results = EventRegistration.search_by_params(organization_id: organization.id)
      expect(results).to include(reg_alice_art)
      expect(results).not_to include(reg_bob_music)
    end
  end

  describe "cancellation emails" do
    it "sends cancellation emails when status changes to cancelled" do
      reg = create(:event_registration, status: "registered")

      expect(NotificationServices::CreateNotification).to receive(:call).with(
        hash_including(kind: "event_registration_cancelled", recipient_role: :person)
      )
      expect(NotificationServices::CreateNotification).to receive(:call).with(
        hash_including(kind: "event_registration_cancelled_fyi", recipient_role: :admin)
      )

      reg.update!(status: "cancelled")
    end

    it "skips the staff FYI (but still notifies the registrant) when no programs mailbox is configured" do
      allow(Setting).to receive(:programs_email).and_return(nil)
      reg = create(:event_registration, status: "registered")

      expect(NotificationServices::CreateNotification).to receive(:call).with(
        hash_including(kind: "event_registration_cancelled", recipient_role: :person)
      )
      expect(NotificationServices::CreateNotification).not_to receive(:call).with(
        hash_including(kind: "event_registration_cancelled_fyi")
      )

      expect { reg.update!(status: "cancelled") }.not_to raise_error
    end

    it "does not send emails when status changes to something other than cancelled" do
      reg = create(:event_registration, status: "registered")

      expect(NotificationServices::CreateNotification).not_to receive(:call)

      reg.update!(status: "attended")
    end

    it "does not send emails when a non-status attribute changes" do
      reg = create(:event_registration, status: "cancelled")

      expect(NotificationServices::CreateNotification).not_to receive(:call)

      reg.update!(scholarship_requested: true)
    end
  end

  describe "registration organizations" do
    it "does not auto-connect the registrant's affiliations on create" do
      org = create(:organization)
      person = create(:person)
      create(:affiliation, person: person, organization: org)

      reg = create(:event_registration, registrant: person)
      expect(reg.organizations).to be_empty
    end
  end

  describe "slug" do
    it "generates a slug on create" do
      registration = create(:event_registration)
      expect(registration.slug).to be_present
      expect(registration.slug.length).to eq(22)
    end

    it "does not change slug on update" do
      registration = create(:event_registration)
      original_slug = registration.slug
      registration.update!(status: "attended")
      expect(registration.reload.slug).to eq(original_slug)
    end

    it "generates unique slugs" do
      slugs = 10.times.map { create(:event_registration).slug }
      expect(slugs.uniq.size).to eq(10)
    end
  end

  describe "#account_status" do
    def registration_for(person)
      create(:event_registration, registrant: person)
    end

    it "is none when the registrant has no user account" do
      expect(registration_for(create(:person, user: nil)).account_status).to eq("none")
    end

    it "is confirmed for a basic account that confirmed its email" do
      person = create(:person)
      AccountRoles.grant!(person.user, :basic)

      expect(registration_for(person).account_status).to eq("confirmed")
    end

    it "is invited for a basic account that hasn't confirmed yet" do
      person = create(:person)
      person.user.update!(confirmed_at: nil)
      AccountRoles.grant!(person.user, :basic)

      expect(registration_for(person).account_status).to eq("invited")
    end

    it "is not_invited when the account has no basic access" do
      expect(registration_for(create(:person, :without_access)).account_status).to eq("not_invited")
    end

    it "is not_invited for a super user without basic access" do
      person = create(:person, :without_access)
      person.user.update!(super_user: true, confirmed_at: nil)

      expect(registration_for(person).account_status).to eq("not_invited")
    end
  end

  describe "#program_statuses" do
    let(:registration) { create(:event_registration) }
    let(:training_date) { registration.event.starts_on }
    let(:linked_org) { create(:organization, name: "Registration Org") }
    let(:other_org) { create(:organization, name: "Other Org") }

    it "classifies only the organization linked to the registration" do
      create(:event_registration_organization, event_registration: registration, organization: linked_org)
      # An unrelated facilitator affiliation to a different org must be ignored.
      create(:affiliation, organization: other_org, person: registration.registrant,
             type: "facilitator", start_date: training_date)

      expect(registration.reload.program_statuses.map(&:status)).to eq([ :new ])
    end

    # The registrant's own affiliation is dated to the training, so it isn't prior
    # history — no exclusion needed to read New (ADR-0001 D5).
    it "is new when the registrant's own affiliation is the org's first, dated to the training" do
      create(:event_registration_organization, event_registration: registration, organization: linked_org)
      create(:affiliation, organization: linked_org, person: registration.registrant,
             type: "facilitator", start_date: training_date)

      expect(registration.reload.program_statuses.map(&:status)).to eq([ :new ])
    end

    it "is ongoing when the linked org already had an active facilitator" do
      create(:event_registration_organization, event_registration: registration, organization: linked_org)
      create(:affiliation, organization: linked_org, type: "facilitator",
             start_date: 2.years.ago, end_date: nil)
      create(:affiliation, organization: linked_org, person: registration.registrant,
             type: "facilitator", start_date: training_date)

      expect(registration.reload.program_statuses.map(&:status)).to eq([ :ongoing ])
    end

    it "counts a facilitator affiliation started earlier the same month as the training" do
      event = create(:event, start_date: Date.new(2026, 6, 20))
      reg = create(:event_registration, event: event)
      create(:event_registration_organization, event_registration: reg, organization: linked_org)
      # Earlier that same month, before the training date — still counts as ongoing.
      create(:affiliation, organization: linked_org, type: "facilitator",
             start_date: Date.new(2026, 6, 5), end_date: nil)
      create(:affiliation, organization: linked_org, person: reg.registrant,
             type: "facilitator", start_date: Date.new(2026, 6, 20))

      expect(reg.reload.program_statuses.map(&:status)).to eq([ :ongoing ])
    end

    it "anchors on the training date and explains itself" do
      create(:event_registration_organization, event_registration: registration, organization: linked_org)

      status = registration.reload.program_statuses.first

      expect(status.as_of).to eq(training_date)
      expect(status.label).to eq("New")
      expect(status.explanation).to include("No facilitator affiliation started before this date")
    end
  end

  describe "onboarding checklist" do
    let(:registration) { create(:event_registration) }
    let(:step) { EventRegistration::CHECKLIST_STEPS.keys.first }

    it "reports a step as completed once a completion row exists" do
      expect(registration.checklist_step_completed?(step)).to be(false)
      create(:event_registration_checklist_completion, event_registration: registration, step: step)
      registration.reload
      expect(registration.checklist_step_completed?(step)).to be(true)
    end

    it "exposes the completion record for a step" do
      completion = create(:event_registration_checklist_completion, event_registration: registration, step: step)
      expect(registration.reload.checklist_completion_for(step)).to eq(completion)
    end
  end

  describe "#payments_sum" do
    it "counts only payment allocations, excluding scholarship" do
      event = create(:event, cost_cents: 3_000)
      reg = create(:event_registration, event: event)
      payment = create(:payment, amount_cents: 1_000, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 1_000)
      scholarship = create(:scholarship, recipient: reg.registrant, amount_cents: 1_500)
      create(:allocation, source: scholarship, allocatable: reg, amount: 1_500)

      reg.reload
      expect(reg.payments_sum).to eq(1_000)        # payment only
      expect(reg.allocations_sum).to eq(2_500)     # payment + scholarship
    end
  end

  describe "#discount_sum" do
    it "counts only discount allocations, excluding payment and scholarship" do
      event = create(:event, cost_cents: 3_000)
      reg = create(:event_registration, event: event)
      payment = create(:payment, amount_cents: 1_000, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 1_000)
      scholarship = create(:scholarship, recipient: reg.registrant, amount_cents: 1_000)
      create(:allocation, source: scholarship, allocatable: reg, amount: 1_000)
      create(:allocation, source: create(:discount, amount_cents: 800), allocatable: reg, amount: 800)

      reg.reload
      expect(reg.discount_sum).to eq(800)
    end
  end

  describe "#scholarship_sum" do
    it "counts only scholarship allocations, excluding payment and discount" do
      event = create(:event, cost_cents: 3_000)
      reg = create(:event_registration, event: event)
      create(:allocation, source: create(:payment, amount_cents: 1_000, amount_cents_remaining: nil), allocatable: reg, amount: 1_000)
      create(:allocation, source: create(:scholarship, recipient: reg.registrant, amount_cents: 1_200), allocatable: reg, amount: 1_200)
      create(:allocation, source: create(:discount, amount_cents: 800), allocatable: reg, amount: 800)

      expect(reg.reload.scholarship_sum).to eq(1_200)
      expect(EventRegistration.includes(:allocations).find(reg.id).scholarship_sum).to eq(1_200)
    end

    it "carries the source's scholarship onto a transferred-in reg" do
      source = create(:event_registration, event: create(:event, cost_cents: 3_000))
      create(:allocation, source: create(:scholarship, recipient: source.registrant, amount_cents: 1_500), allocatable: source, amount: 1_500)
      transferred_in = create(:event_registration, registrant: source.registrant, transferred_from_registration: source)

      expect(transferred_in.scholarship_sum).to eq(1_500)
    end
  end

  describe "#receipt_available?" do
    let(:event) { create(:event, cost_cents: 10_000) }
    let(:reg) { create(:event_registration, event: event) }

    it "is false for a free event" do
      free_reg = create(:event_registration, event: create(:event, cost_cents: 0))
      expect(free_reg.receipt_available?).to be(false)
    end

    it "is true once an actual payment settles the balance in full" do
      payment = create(:payment, type: "CashPayment", amount_cents: 10_000, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 10_000)

      expect(reg.reload.receipt_available?).to be(true)
    end

    it "is false when the balance is cleared purely by scholarship and discount" do
      scholarship = create(:scholarship, recipient: reg.registrant, amount_cents: 6_000)
      create(:allocation, source: scholarship, allocatable: reg, amount: 6_000)
      create(:allocation, source: create(:discount, amount_cents: 4_000), allocatable: reg, amount: 4_000)

      expect(reg.reload.paid_in_full?).to be(true)  # balance is zero...
      expect(reg.receipt_available?).to be(false)   # ...but no money was received
    end

    it "is false while a balance remains, even with a partial payment" do
      payment = create(:payment, type: "CashPayment", amount_cents: 4_000, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 4_000)

      expect(reg.reload.receipt_available?).to be(false)
    end

    it "mirrors the source for a transferred-in reg (no re-billing here)" do
      payment = create(:payment, type: "CashPayment", amount_cents: 10_000, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 10_000)
      transferred_in = create(:event_registration, event: create(:event, cost_cents: 20_000),
        registrant: reg.registrant, transferred_from_registration: reg)

      # The new event costs $200, but the source paid its balance in full, so the
      # transfer owes nothing here — remaining is zero and the receipt is available.
      expect(transferred_in.remaining_cost).to eq(0)
      expect(transferred_in.receipt_available?).to be(true)
    end
  end

  describe "payment reads from a preloaded allocations association" do
    it "issues no per-row queries when allocations are preloaded" do
      event = create(:event, cost_cents: 1_000)
      reg = create(:event_registration, event: event)
      payment = create(:payment, amount_cents: 1_000, amount_cents_remaining: nil)
      create(:allocation, source: payment, allocatable: reg, amount: 1_000)

      preloaded = EventRegistration.includes(:allocations, :event).find(reg.id)

      queries = []
      subscriber = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") do
        preloaded.allocations_sum
        preloaded.payments_sum
        preloaded.discounted?
        preloaded.paid_in_full?
        preloaded.partially_paid?
      end

      expect(queries).to be_empty
      expect(preloaded.paid_in_full?).to be(true)
    end
  end

  describe "attendance time entries" do
    let(:registration) { create(:event_registration) }

    describe "#signed_in? / #open_attendance_entry" do
      it "is signed in while today's entry has no sign-out" do
        entry = create(:event_attendance_time_entry, :open, event_registration: registration,
          signed_in_at: Time.zone.now.change(hour: 9))
        expect(registration.signed_in?).to be(true)
        expect(registration.open_attendance_entry).to eq(entry)
      end

      it "is not signed in once every entry is closed" do
        create(:event_attendance_time_entry, event_registration: registration)
        expect(registration.signed_in?).to be(false)
        expect(registration.open_attendance_entry).to be_nil
      end

      # A forgotten sign-out must not follow the registrant into the next training
      # day, where it would block the new day's sign-in and, once closed, bank a
      # ~24-hour session. Staff close it from the attendance report instead.
      it "ignores an entry left open on an earlier day" do
        stale = create(:event_attendance_time_entry, :open, event_registration: registration,
          signed_in_at: 1.day.ago.change(hour: 9))
        expect(registration.signed_in?).to be(false)
        expect(registration.open_attendance_entry).to be_nil
        expect(registration.open_attendance_entry(1.day.ago.to_date)).to eq(stale)
      end
    end

    describe "#attendance_entries_on" do
      it "returns that day's entries in sign-in order" do
        second = create(:event_attendance_time_entry, event_registration: registration,
          signed_in_at: Time.zone.local(2026, 7, 23, 11, 0), signed_out_at: Time.zone.local(2026, 7, 23, 12, 0))
        first = create(:event_attendance_time_entry, event_registration: registration,
          signed_in_at: Time.zone.local(2026, 7, 23, 8, 50), signed_out_at: Time.zone.local(2026, 7, 23, 10, 34))
        create(:event_attendance_time_entry, event_registration: registration,
          signed_in_at: Time.zone.local(2026, 7, 24, 8, 50), signed_out_at: Time.zone.local(2026, 7, 24, 10, 0))

        expect(registration.attendance_entries_on(Date.new(2026, 7, 23))).to eq([ first, second ])
      end
    end

    describe "#forgotten_sign_out_entry / #forgotten_sign_out_at" do
      # A two-day training running 9:00–16:00 each day.
      let(:event) do
        create(:event, start_date: Time.zone.local(2026, 7, 23, 9, 0), end_date: Time.zone.local(2026, 7, 24, 16, 0))
      end
      let(:registration) { create(:event_registration, event: event) }

      around { |example| travel_to(Time.zone.local(2026, 7, 24, 10, 0)) { example.run } }

      it "stamps an earlier day's forgotten sign-out with that day's scheduled end" do
        stale = create(:event_attendance_time_entry, :open, event_registration: registration,
          signed_in_at: Time.zone.local(2026, 7, 23, 9, 5))

        expect(registration.forgotten_sign_out_entry).to eq(stale)
        expect(registration.forgotten_sign_out_at(stale)).to eq(Time.zone.local(2026, 7, 23, 16, 0))
      end

      it "ignores today's open entry — that one is closed by the ordinary Sign out" do
        create(:event_attendance_time_entry, :open, event_registration: registration,
          signed_in_at: Time.zone.local(2026, 7, 24, 9, 5))

        expect(registration.forgotten_sign_out_entry).to be_nil
      end

      it "ignores earlier days that were closed properly" do
        create(:event_attendance_time_entry, event_registration: registration,
          signed_in_at: Time.zone.local(2026, 7, 23, 9, 0), signed_out_at: Time.zone.local(2026, 7, 23, 16, 0))

        expect(registration.forgotten_sign_out_entry).to be_nil
      end

      # With no end time on the event there's no scheduled end to stamp, so the
      # one-click close isn't offered either.
      it "declines when the event has no end time" do
        event.update!(end_date: Time.zone.local(2026, 7, 24))
        create(:event_attendance_time_entry, :open, event_registration: registration,
          signed_in_at: Time.zone.local(2026, 7, 23, 9, 5))

        expect(registration.forgotten_sign_out_entry).to be_nil
      end

      # Nothing sensible to stamp, so it isn't offered as a one-click close — staff
      # correct it on the attendance report instead.
      it "declines a sign-in recorded after that day had already ended" do
        late = create(:event_attendance_time_entry, :open, event_registration: registration,
          signed_in_at: Time.zone.local(2026, 7, 23, 18, 0))

        expect(registration.forgotten_sign_out_at(late)).to be_nil
        expect(registration.forgotten_sign_out_entry).to be_nil
      end
    end
  end

  describe "#form_answers_registration" do
    let(:person) { create(:person) }
    let(:original) { create(:event_registration, registrant: person, status: "transferred_out") }
    let(:registration) { create(:event_registration, registrant: person, transferred_from_registration: original) }

    before do
      form = create(:form)
      create(:event_form, :registration, event: original.event, form: form)
      create(:form_submission, person: person, form: form, event: original.event)
    end

    it "is the original for a transferred-in registrant who answered there" do
      expect(registration.form_answers_registration).to eq(original)
      expect(original).to be_registration_form_submitted
    end

    it "is itself once the registrant also answered at the new event" do
      form = create(:form)
      create(:event_form, :registration, event: registration.event, form: form)
      create(:form_submission, person: person, form: form, event: registration.event)

      expect(registration.form_answers_registration).to eq(registration)
    end

    it "is itself without a transfer" do
      expect(original.form_answers_registration).to eq(original)
    end
  end

  describe "#marked_attended_on" do
    let(:zone) { Time.find_zone(Event::PROGRAM_ZONE) }
    let(:registration) { create(:event_registration, status: "registered") }

    after { travel_back }

    it "records the program day it's marked attended and clears it when un-marked" do
      travel_to(zone.local(2026, 3, 3, 22))
      registration.update!(status: "attended")
      expect(registration.marked_attended_on).to eq(Date.new(2026, 3, 3))

      travel_to(zone.local(2026, 4, 9, 12))
      registration.update!(scholarship_requested: true)
      expect(registration.reload.marked_attended_on).to eq(Date.new(2026, 3, 3))

      registration.update!(status: "no_show")
      expect(registration.marked_attended_on).to be_nil
    end

    it "keeps a day set alongside the status" do
      registration.update!(status: "attended", marked_attended_on: Date.new(2024, 3, 14))

      expect(registration.reload.marked_attended_on).to eq(Date.new(2024, 3, 14))
    end

    it "keeps a corrected day on an attended registration across later saves" do
      registration.update!(status: "attended")
      registration.update!(marked_attended_on: Date.new(2026, 2, 14))
      registration.update!(scholarship_requested: true)

      expect(registration.reload.marked_attended_on).to eq(Date.new(2026, 2, 14))
    end

    it "starts an on-demand registration marked before the day was recorded on its sign-up day" do
      on_demand = create(:event, facilitator_training: true, on_demand: true,
                                 start_date: zone.local(2026, 1, 1, 9), end_date: zone.local(2026, 12, 31, 17))
      registration = create(:event_registration, event: on_demand)
      registration.update_columns(status: "attended", marked_attended_on: nil, created_at: zone.local(2026, 5, 6, 10))

      expect(registration.facilitator_start_on).to eq(Date.new(2026, 5, 6))
    end
  end
end
