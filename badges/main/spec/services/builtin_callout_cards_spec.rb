require "rails_helper"

RSpec.describe BuiltinCalloutCards do
  let(:event) { create(:event) }
  let(:registration) { create(:event_registration, event:) }

  def card_titles(reg)
    described_class.new(reg).cards.map(&:title)
  end

  def card(reg, title)
    described_class.new(reg).cards.find { |c| c.title == title }
  end

  def add_scholarship_form(event)
    create(:event_form, :scholarship, event:)
  end

  describe "#cards" do
    it "shows the staff card only once the event has connected staff" do
      # An empty roster is nothing to link to, so the staff card gates on the event
      # having staff — like every other fallback card gates on its own config.
      expect(card_titles(registration)).to eq([ "Make your payment" ])

      create(:event_staff, event:)
      expect(card_titles(registration)).to eq([ "Make your payment", "Your event team" ])
    end

    it "omits the payment card for a free event" do
      event.update!(cost_cents: 0)
      expect(card_titles(registration)).not_to include("Payment")
    end

    context "on a transferred-in ticket whose new event is free" do
      let(:event) { create(:event, cost_cents: 0) }
      let(:source) { create(:event_registration, event: create(:event, cost_cents: 10_000), status: "transferred_out") }

      before { registration.update!(transferred_from_registration: source) }

      it "shows the balance carried from the original event" do
        expect(card(registration, "Make your payment").badge).to eq("$100 due")
      end
    end

    context "on a transferred-out ticket" do
      let(:event) { create(:event, cost_cents: 10_000) }
      let!(:destination) do
        create(:event_registration, event: create(:event, cost_cents: 10_000, payment_due_deadline: nil),
          registrant: registration.registrant, transferred_from_registration: registration)
      end

      before { registration.update!(status: "transferred_out") }

      def allocate(reg, amount)
        create(:allocation, allocatable: reg, amount: amount,
          source: create(:payment, person: reg.registrant, amount_cents: amount, amount_cents_remaining: amount))
      end

      it "reads Paid once the new registration clears the balance" do
        allocate(registration, 4_000)
        allocate(destination, 6_000)

        expect(card(registration.reload, "Payment").badge).to eq("Paid")
      end

      it "shows what's left across both registrations" do
        allocate(registration, 4_000)
        allocate(destination, 1_000)

        expect(card(registration.reload, "Make your payment").badge).to eq("$50 due")
      end
    end

    it "hides participation cards but keeps financial ones once transferred out" do
      event.update!(videoconference_url: "https://example.zoom.us/j/1")
      create(:event_staff, event:)
      registration.update!(status: "transferred_out")

      titles = card_titles(registration)
      expect(titles).to include("Make your payment")
      expect(titles).not_to include("Videoconference", "Your event team")
    end

    it "never surfaces the row-driven Handouts or FAQ cards in the code fallback" do
      # These are admin-published now — there's no code fallback for them, even on
      # a facilitator training.
      event.update!(facilitator_training: true)
      expect(card_titles(registration)).not_to include("Handouts", "Frequently asked questions")
    end

    it "skips a built-in card the event has materialized (it renders from the row instead)" do
      event.update!(ce_hours_offered: 6)
      license = create(:professional_license, :placeholder, person: registration.registrant)
      create(:continuing_education_registration, event_registration: registration, professional_license: license)
      create(:registration_ticket_callout, event:, builtin_key: "ce_hours", title: "CE hours")

      # Materialized, so the code fallback omits it — the row renders it instead.
      expect(card_titles(registration.reload)).not_to include("CE hours")
    end

    it "makes the payment card an action card while a balance is due, reference once paid" do
      due = card(registration, "Make your payment")
      expect(due.theme).to eq(DomainTheme.swatch("orange"))
      expect(due.badge).to end_with("due")
      expect(due.badge_classes).to be_nil
      expect(due.trailing_icon).to eq("fa-solid fa-arrow-right")

      create(:allocation, source: create(:payment), allocatable: registration, amount: event.cost_cents)
      paid = card(registration, "Payment")
      expect(paid.theme).to eq(DomainTheme.swatch("blue"))
      expect(paid.badge).to eq("Paid")
      expect(paid.badge_classes).to include("blue")
      expect(paid.trailing_icon).to eq("fa-solid fa-arrow-right")
    end

    it "appends the ticket payment deadline to the due badge when the event sets one" do
      event.update!(payment_due_deadline: Time.zone.local(2026, 4, 9, 17, 0))
      due = card(registration, "Make your payment")
      expect(due.badge).to eq("$10.99 due by Apr 9")
    end

    it "shows a plain due badge when the event sets no payment deadline" do
      event.update!(payment_due_deadline: nil)
      due = card(registration, "Make your payment")
      expect(due.badge).to eq("$10.99 due")
    end

    it "uses the arrow trailing icon for every card" do
      event.update!(videoconference_url: "https://example.zoom.us/j/1")
      trailing = described_class.new(registration).cards.map(&:trailing_icon).uniq
      expect(trailing).to eq([ "fa-solid fa-arrow-right" ])
    end

    it "shows the certificate card in the fallback set only once it is available" do
      expect(card_titles(registration)).not_to include("Certificate of completion")

      event.update!(start_date: 3.days.ago, end_date: 2.days.ago)
      registration.update!(status: "attended")
      expect(card_titles(registration)).to include("Certificate of completion")
    end

    it "shows the videoconference card only when the event has a link" do
      expect(card_titles(registration)).not_to include("Videoconference")
      event.update!(videoconference_url: "https://example.zoom.us/j/123")
      expect(card_titles(registration)).to include("Videoconference")
    end

    it "shows the CE card once the registrant has requested CE credit" do
      event.update!(ce_hours_offered: 6)
      license = create(:professional_license, :placeholder, person: registration.registrant)
      create(:continuing_education_registration, event_registration: registration, professional_license: license)
      expect(card_titles(registration.reload)).to include(event.ce_hours_label)
    end

    it "invites a not-yet-requested registrant to request CE while the window is open" do
      event.update!(ce_hours_offered: 6, ce_hours_cost_cents: 15_000, ce_hours_request_deadline: Date.current + 1.day)
      invite = card(registration, event.ce_hours_label)
      expect(invite.subtitle).to eq("Request continuing education credit")
      expect(invite.badge).to eq("Request CE by #{(Date.current + 1.day).strftime("%b %-d")}")
      expect(invite.theme).to eq(DomainTheme.swatch("teal"))
    end

    it "invites a not-yet-requested registrant when the event sets no request deadline" do
      event.update!(ce_hours_offered: 6)
      expect(card_titles(registration)).to include(event.ce_hours_label)
    end

    it "stops inviting once the CE request deadline has passed" do
      event.update!(ce_hours_offered: 6, ce_hours_request_deadline: Date.current - 1.day)
      expect(card_titles(registration)).not_to include(event.ce_hours_label)
    end

    it "omits the CE card when the event offers no CE hours, even with a CE registration" do
      license = create(:professional_license, :placeholder, person: registration.registrant)
      create(:continuing_education_registration, event_registration: registration, professional_license: license)
      expect(card_titles(registration.reload)).not_to include(event.ce_hours_label)
    end

    it "omits the scholarship card when the event has no scholarship form, even when requested" do
      registration.update!(scholarship_requested: true)
      expect(card_titles(registration)).not_to include("Scholarship")
    end

    it "renders scholarship + CE cards in preview even when the event isn't configured for them" do
      # No scholarship form and no CE hours, so config_gap would hide both on a real
      # ticket; the sample-ticket preview illustrates the registrant's options instead.
      registration.update!(scholarship_requested: true)
      license = create(:professional_license, :placeholder, person: registration.registrant)
      create(:continuing_education_registration, event_registration: registration, professional_license: license)

      preview_titles = described_class.new(registration.reload, preview: true).cards.map(&:title)
      expect(preview_titles).to include("Scholarship", event.ce_hours_label)
    end

    it "turns the CE card orange while a balance is due, teal once paid" do
      event.update!(ce_hours_offered: 6, ce_hours_cost_cents: 15_000)
      license = create(:professional_license, :placeholder, person: registration.registrant)
      ce = create(:continuing_education_registration, event_registration: registration, professional_license: license)

      # Balance due, license still needed: orange card, amber chip naming what's needed.
      needs = card(registration.reload, event.ce_hours_label)
      expect(needs.theme).to eq(DomainTheme.swatch("orange"))
      expect(needs.subtitle).to eq("6 hours")
      expect(needs.badge).to eq("$150 · License number needed")
      expect(needs.badge_classes).to be_nil

      # License provided but still owing: orange card, amber "$X due" chip like the payment card.
      license.update!(number: "LIC123")
      due = card(registration.reload, event.ce_hours_label)
      expect(due.theme).to eq(DomainTheme.swatch("orange"))
      expect(due.badge).to eq("$150 due")
      expect(due.badge_classes).to be_nil

      # Paid in full: resting teal card, no "due" chip.
      create(:allocation, allocatable: ce, amount: 15_000)
      paid = card(registration.reload, event.ce_hours_label)
      expect(paid.theme).to eq(DomainTheme.swatch("teal"))
      expect(paid.badge).to be_nil

      # Denied by an admin: a Not approved chip.
      ce.update!(denied_at: Time.current)
      expect(card(registration.reload, event.ce_hours_label).badge).to eq("Not approved")
    end

    it "names the CE request deadline on the license-needed badge" do
      event.update!(ce_hours_offered: 6, ce_hours_cost_cents: 15_000, ce_hours_request_deadline: Date.new(2026, 7, 1))
      license = create(:professional_license, :placeholder, person: registration.registrant)
      create(:continuing_education_registration, event_registration: registration, professional_license: license)
      expect(card(registration.reload, event.ce_hours_label).badge).to eq("$150 · License number needed by Jul 1")
    end

    it "appends the CE payment deadline to the amount-due badge, dropping it once paid" do
      event.update!(ce_hours_offered: 6, ce_hours_cost_cents: 15_000, ce_payment_due_deadline: Date.new(2026, 8, 15))
      license = create(:professional_license, person: registration.registrant, number: "LIC123")
      ce_reg = create(:continuing_education_registration, event_registration: registration, professional_license: license)
      expect(card(registration.reload, event.ce_hours_label).badge).to eq("$150 due by Aug 15")

      create(:allocation, source: create(:payment), allocatable: ce_reg, amount: ce_reg.cost_cents)
      expect(card(registration.reload, event.ce_hours_label).badge).to be_nil
    end

    it "shows the scholarship card only when requested, without an amount chip until awarded" do
      add_scholarship_form(event)
      expect(card_titles(registration)).not_to include("Scholarship")
      registration.update!(scholarship_requested: true)
      scholarship_card = card(registration, "Scholarship")
      expect(scholarship_card.subtitle).to eq("Your scholarship request status")
      expect(scholarship_card.badge).to be_nil
      expect(scholarship_card.theme).to eq(DomainTheme.swatch(DomainTheme.color_for(:scholarships)))
    end

    it "prompts to accept the agreement, without an amount chip, until it is signed" do
      add_scholarship_form(event)
      registration.update!(scholarship_requested: true)
      scholarship = create(:scholarship, amount_cents: 25_000, tasks_completed: true, agreement_signed: false)
      create(:allocation, source: scholarship, allocatable: registration, amount: 1000)
      scholarship_card = card(registration, "Scholarship")
      expect(scholarship_card.subtitle).to eq("Review and accept your scholarship agreement")
      expect(scholarship_card.badge).to be_nil
      expect(scholarship_card.theme).to eq(DomainTheme.swatch("amber"))
    end

    it "shows a pending request moved in by a transfer even without a scholarship form" do
      source = create(:event_registration, registrant: registration.registrant, status: "transferred_out")
      registration.update!(transferred_from_registration: source, scholarship_requested: true)

      expect(card(registration, "Scholarship")&.subtitle).to eq("Your scholarship request status")
    end

    context "for a transferred-in recipient with the award on the original registration" do
      let(:source) { create(:event_registration, registrant: registration.registrant, status: "transferred_out") }
      let(:scholarship) { create(:scholarship, recipient: registration.registrant, amount_cents: 25_000, tasks_completed: true) }

      before do
        add_scholarship_form(event)
        create(:allocation, source: scholarship, allocatable: source, amount: 1000)
        registration.update!(transferred_from_registration: source)
      end

      it "prompts them to accept until the agreement is signed" do
        scholarship_card = card(registration, "Scholarship")

        expect(scholarship_card.subtitle).to eq("Review and accept your scholarship agreement")
        expect(scholarship_card.badge).to be_nil
        expect(scholarship_card.theme).to eq(DomainTheme.swatch("amber"))
      end

      it "keeps the card when the new event has no scholarship form" do
        EventForm.where(event:, role: "scholarship").destroy_all

        expect(card(registration.reload, "Scholarship")).to be_present
      end

      it "shows the awarded amount once signed" do
        scholarship.accept_agreement!

        scholarship_card = card(registration.reload, "Scholarship")

        expect(scholarship_card.subtitle).to eq("Your award — amount, funder, and tasks")
        expect(scholarship_card.badge).to eq(MoneyFormatter.dollars_from_cents(25_000))
      end

      it "totals the original award and one added after the transfer once both are signed" do
        top_up = create(:scholarship, recipient: registration.registrant, amount_cents: 99, tasks_completed: true)
        create(:allocation, source: top_up, allocatable: registration, amount: 99)
        scholarship.accept_agreement!

        expect(card(registration.reload, "Scholarship").subtitle).to eq("Review and accept your scholarship agreement")

        top_up.accept_agreement!

        expect(card(registration.reload, "Scholarship").badge).to eq(MoneyFormatter.dollars_from_cents(25_099))
      end

      it "flags tasks still outstanding on the award" do
        scholarship.accept_agreement!
        scholarship.update!(tasks_completed: false)

        expect(card(registration.reload, "Scholarship").badge).to include("Tasks outstanding")
      end

      it "shows a decline" do
        scholarship.decline_agreement!("Timing no longer works")

        scholarship_card = card(registration.reload, "Scholarship")

        expect(scholarship_card.subtitle).to eq("You declined this award")
        expect(scholarship_card.badge).to eq("Declined")
      end

      it "says the recipients survey waits on their acceptance" do
        callout = create(:registration_ticket_callout, event:, builtin_key: "scholarship")
        callout.registration_ticket_callout_forms.create!(form: create(:form, role: "recipient_survey"), display_from: 1.day.ago)

        expect(described_class.new(registration.reload).card_for(callout).badge).to eq("Survey opens once you accept")
      end
    end

    it "turns the scholarship card amber while award tasks are outstanding" do
      add_scholarship_form(event)
      registration.update!(scholarship_requested: true)
      scholarship = create(:scholarship, recipient: registration.registrant, tasks_completed: false, agreement_signed: true)
      create(:allocation, source: scholarship, allocatable: registration, amount: 1000)

      expect(card(registration, "Scholarship").theme).to eq(DomainTheme.swatch("amber"))
    end

    it "flags an awarded scholarship with outstanding tasks in an amber chip" do
      add_scholarship_form(event)
      registration.update!(scholarship_requested: true)
      scholarship = create(:scholarship, amount_cents: 25_000, tasks_completed: false, agreement_signed: true)
      create(:allocation, source: scholarship, allocatable: registration, amount: 1000)
      scholarship_card = card(registration, "Scholarship")
      expect(scholarship_card.badge).to eq("$250 · Tasks outstanding")
      expect(scholarship_card.badge_classes).to be_nil
    end

    it "shows a fuchsia amount chip once the agreement is signed and tasks are complete" do
      add_scholarship_form(event)
      registration.update!(scholarship_requested: true)
      scholarship = create(:scholarship, amount_cents: 25_000, tasks_completed: true, agreement_signed: true)
      create(:allocation, source: scholarship, allocatable: registration, amount: 1000)
      scholarship_card = card(registration, "Scholarship")
      expect(scholarship_card.badge).to eq("$250")
      expect(scholarship_card.badge_classes).to include("fuchsia")
    end

    it "stops prompting for the agreement once the recipient declines" do
      add_scholarship_form(event)
      registration.update!(scholarship_requested: true)
      scholarship = create(:scholarship, recipient: registration.registrant, amount_cents: 1000)
      create(:allocation, source: scholarship, allocatable: registration, amount: 1000)
      scholarship.reload.decline_agreement!("Timing no longer works")

      scholarship_card = card(registration.reload, "Scholarship")
      expect(scholarship_card.subtitle).to eq("You declined this award")
      expect(scholarship_card.badge).to eq("Declined")
      expect(scholarship_card.badge_classes).to include("red")
      expect(scholarship_card.theme).to eq(DomainTheme.swatch(DomainTheme.color_for(:scholarships)))
    end

    it "tracks a newer award offered after a decline" do
      add_scholarship_form(event)
      registration.update!(scholarship_requested: true)
      # Decline first: it zeroes the allocation, freeing the cost for the live award.
      declined = create(:scholarship, recipient: registration.registrant, amount_cents: 10_000)
      create(:allocation, source: declined, allocatable: registration, amount: 1000)
      declined.reload.decline_agreement!("Timing no longer works")
      live = create(:scholarship, recipient: registration.registrant, amount_cents: 25_000, tasks_completed: true, agreement_signed: true)
      create(:allocation, source: live, allocatable: registration.reload, amount: 1000)

      scholarship_card = card(registration.reload, "Scholarship")
      expect(scholarship_card.subtitle).to eq("Your award — amount, funder, and tasks")
      expect(scholarship_card.badge).to eq("$250")
      expect(scholarship_card.badge_classes).to include("fuchsia")
    end

    it "reads as declined when the newest award is declined" do
      add_scholarship_form(event)
      registration.update!(scholarship_requested: true)
      older = create(:scholarship, recipient: registration.registrant, amount_cents: 25_000, tasks_completed: true, agreement_signed: true)
      create(:allocation, source: older, allocatable: registration, amount: 500)
      newer = create(:scholarship, recipient: registration.registrant, amount_cents: 10_000)
      create(:allocation, source: newer, allocatable: registration.reload, amount: 500)
      newer.reload.decline_agreement!("Timing no longer works")

      scholarship_card = card(registration.reload, "Scholarship")
      expect(scholarship_card.subtitle).to eq("You declined this award")
      expect(scholarship_card.badge).to eq("Declined")
    end

    it "orders the code-fallback cards from payment downward" do
      # Handouts/FAQ/art supplies are row-driven, so they never appear in this fallback.
      event.update!(facilitator_training: true, ce_hours_offered: 6,
                    videoconference_url: "https://example.zoom.us/j/123",
                    start_date: 3.days.ago, end_date: 2.days.ago)
      add_scholarship_form(event)
      create(:event_staff, event:)
      registration.update!(status: "attended", scholarship_requested: true)
      license = create(:professional_license, :placeholder, person: registration.registrant)
      create(:continuing_education_registration, event_registration: registration, professional_license: license)
      expect(card_titles(registration)).to eq([
        "Make your payment",
        "Scholarship",
        event.ce_hours_label,
        "Videoconference",
        "Your event team",
        "Certificate of completion"
      ])
    end
  end

  describe "#card_for" do
    it "uses the row's editable presentation (title/subtitle/colour) but the app's live badge/link" do
      # Videoconference isn't app-coloured, so the row's colour is honoured.
      event.update!(videoconference_url: "https://example.com/z")
      callout = create(:registration_ticket_callout, event:, builtin_key: "videoconference",
        title: "Your documents", subtitle: "Downloads", color_class: "green")

      card = described_class.new(registration).card_for(callout)
      expect(card.title).to eq("Your documents")         # from the row
      expect(card.subtitle).to eq("Downloads")           # from the row
      expect(card.theme).to eq(DomainTheme.swatch("green")) # from the row
    end

    it "keeps Payment's live-status colour, overriding the selected colour" do
      event.update!(cost_cents: 5_000)
      callout = create(:registration_ticket_callout, event:, builtin_key: "payment",
        title: "Pay your balance", color_class: "green")

      card = described_class.new(registration).card_for(callout)
      expect(card.title).to eq("Pay your balance")          # row still owns text
      expect(card.theme).to eq(DomainTheme.swatch("orange")) # app colour (balance due), not green
      expect(card.badge).to end_with("due")
    end

    it "badges a materialized certificate row as pending until it unlocks" do
      callout = create(:registration_ticket_callout, event:, builtin_key: "certificate",
        title: "Certificate of completion")

      # Certificate isn't unlocked (event not ended, not attended), but the card
      # still shows so the registrant knows one is coming — badged as pending.
      card = described_class.new(registration).card_for(callout)
      expect(card).to be_present
      expect(card.badge).to eq("Available after the event")
    end

    # The deadline goes in the badge, not the subtitle: card_for overwrites title
    # and subtitle with the admin row's values, so a subtitle would be discarded.
    it "badges the pending certificate with the completion deadline when the event has one" do
      event.update!(completion_deadline: Date.new(2026, 8, 30))
      callout = create(:registration_ticket_callout, event:, builtin_key: "certificate",
        title: "Certificate of completion", subtitle: "View and download your certificate")

      card = described_class.new(registration).card_for(callout)
      expect(card.badge).to eq("Complete by Aug 30")
    end

    it "returns nil for a behavioral card that truly can't apply (no videoconference URL)" do
      callout = create(:registration_ticket_callout, event:, builtin_key: "videoconference",
        title: "Videoconference")

      expect(described_class.new(registration).card_for(callout)).to be_nil
    end

    it "links the staff card to the registrant's roster page, keeping the row's text" do
      create(:event_staff, event:)
      callout = create(:registration_ticket_callout, event:, builtin_key: "staff",
        title: "Meet our team", subtitle: "Who you'll learn from")

      card = described_class.new(registration).card_for(callout)
      expect(card.title).to eq("Meet our team")            # row owns the text
      expect(card.href).to eq("/registration/#{registration.slug}/staff")
    end

    it "returns nil for a materialized staff row when the event has no staff" do
      callout = create(:registration_ticket_callout, event:, builtin_key: "staff",
        title: "Your event team")

      expect(described_class.new(registration).card_for(callout)).to be_nil
    end

    it "keeps the live CE deadline badge on a materialized CE row" do
      event.update!(ce_hours_offered: 6, ce_hours_cost_cents: 15_000, ce_payment_due_deadline: Date.new(2026, 8, 15))
      license = create(:professional_license, person: registration.registrant, number: "LIC123")
      create(:continuing_education_registration, event_registration: registration, professional_license: license)
      callout = create(:registration_ticket_callout, event:, builtin_key: "ce_hours", title: "CE credit")

      card = described_class.new(registration.reload).card_for(callout)
      expect(card.title).to eq("CE credit")            # row owns the text
      expect(card.badge).to eq("$150 due by Aug 15")   # app keeps the live deadline badge
    end
  end

  describe "Scholarship card recipients survey chip" do
    let(:event) { create(:event, start_date: 3.days.ago, end_date: 2.days.ago) }
    let(:survey_form) { create(:form) }
    let(:callout) { create(:registration_ticket_callout, event:, builtin_key: "scholarship", title: "Scholarship") }
    let!(:survey_link) { callout.registration_ticket_callout_forms.create!(form: survey_form) }

    before do
      add_scholarship_form(event)
      registration.update!(scholarship_requested: true)
    end

    def award(signed:, tasks_completed: true)
      scholarship = create(:scholarship, recipient: registration.registrant, amount_cents: 25_000,
        agreement_signed: signed, tasks_completed:)
      create(:allocation, source: scholarship, allocatable: registration, amount: 1000)
    end

    def scholarship_card
      described_class.new(registration.reload).card_for(callout)
    end

    it "says the survey opens once the recipient accepts" do
      award(signed: false)
      expect(scholarship_card.badge).to eq("Survey opens once you accept")
    end

    it "names the drip date, not the agreement, when the date is still ahead" do
      award(signed: false)
      survey_link.update!(display_from: 1.week.from_now)
      expect(scholarship_card.badge).to eq("Survey opens #{1.week.from_now.strftime("%b %-d")}")
    end

    it "holds a dateless survey until the training ends" do
      event.update!(start_date: 2.days.from_now, end_date: 3.days.from_now)
      award(signed: true)
      expect(scholarship_card.badge).to eq("$250 · Survey opens after the training")
    end

    it "holds a dateless survey until the recipient signs out" do
      award(signed: true)
      create(:event_attendance_time_entry, :open, event_registration: registration)
      expect(scholarship_card.badge).to eq("$250 · Survey opens once you sign out")
    end

    it "names the drip date while the survey is held" do
      award(signed: true)
      survey_link.update!(display_from: Time.zone.local(2026, 12, 4, 9))
      travel_to Time.zone.local(2026, 11, 1) do
        expect(scholarship_card.badge).to eq("$250 · Survey opens Dec 4")
      end
    end

    it "flags the survey as due in amber once open, even with tasks outstanding" do
      award(signed: true, tasks_completed: false)
      card = scholarship_card
      expect(card.badge).to eq("$250 · Tasks outstanding · Survey due")
      expect(card.badge_classes).to be_nil
      expect(card.theme).to eq(DomainTheme.swatch("amber"))
    end

    it "drops the survey chip once it's submitted" do
      award(signed: true)
      registration.mark_post_survey_completed!
      card = scholarship_card
      expect(card.badge).to eq("$250")
      expect(card.badge_classes).to include("fuchsia")
    end

    it "adds no survey chip when the callout links no form" do
      survey_link.destroy!
      award(signed: true)
      expect(scholarship_card.badge).to eq("$250")
    end
  end

  describe "CE card attendance reminder" do
    # Paid CE registration on a training day so the sign-in nudge is live.
    let(:event) do
      create(:event, ce_hours_offered: 6, ce_hours_cost_cents: 15_000,
        start_date: Time.zone.local(2026, 7, 23, 9, 0),
        end_date: Time.zone.local(2026, 7, 23, 16, 0),
        registration_close_date: Time.zone.local(2026, 7, 20, 9, 0))
    end

    before { travel_to Time.zone.local(2026, 7, 23, 10, 0) }
    after { travel_back }

    def pay_ce!
      license = create(:professional_license, person: registration.registrant, number: "LIC123")
      ce = create(:continuing_education_registration, event_registration: registration, professional_license: license)
      create(:allocation, source: create(:payment), allocatable: ce, amount: ce.cost_cents)
      registration.reload
    end

    it "nudges to sign in during the window once paid, in orange" do
      pay_ce!
      ce_card = card(registration, event.ce_hours_label)
      expect(ce_card.badge).to eq("Sign in for today")
      expect(ce_card.theme).to eq(DomainTheme.swatch("orange"))
    end

    # The sheet opens on any paid licence, so the nudge has to as well — someone
    # part-way through paying for a second licence still signs in for the first.
    it "nudges when only one of two licences is paid" do
      pay_ce!
      create(:continuing_education_registration, event_registration: registration,
        professional_license: create(:professional_license, person: registration.registrant, number: "LIC999"))

      expect(card(registration.reload, event.ce_hours_label).badge).to eq("Sign in for today")
    end

    it "shows a signed-in chip while an entry is open, in teal" do
      pay_ce!
      create(:event_attendance_time_entry, :open, event_registration: registration)
      ce_card = card(registration.reload, event.ce_hours_label)
      expect(ce_card.badge).to eq("Signed in")
      expect(ce_card.theme).to eq(DomainTheme.swatch("teal"))
      expect(ce_card.badge_classes).to include("teal")
    end

    it "falls back to the resting CE status badge outside the sign-in window" do
      pay_ce!
      travel_to Time.zone.local(2026, 7, 23, 20, 0)
      # Fully paid with no license number needed → no resting badge, and no nudge.
      expect(card(registration.reload, event.ce_hours_label).badge).to be_nil
    end
  end
end
