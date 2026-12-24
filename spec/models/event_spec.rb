require "rails_helper"

RSpec.describe Event, type: :model do
  describe "validations" do
    it { should validate_presence_of(:title) }
    it { should validate_presence_of(:start_date) }
    it { should validate_presence_of(:end_date) }
    it { should validate_numericality_of(:cost_cents).is_greater_than_or_equal_to(0).allow_nil }
    it { should validate_inclusion_of(:template).in_array(Event::TEMPLATE_KEYS) }

    describe "abbreviation uniqueness" do
      it "rejects a duplicate abbreviation" do
        create(:event, abbreviation: "TOS205")
        event = build(:event, abbreviation: "TOS205")
        expect(event).not_to be_valid
        expect(event.errors[:abbreviation]).to be_present
      end

      it "rejects a duplicate abbreviation regardless of case" do
        create(:event, abbreviation: "TOS205")
        event = build(:event, abbreviation: "tos205")
        expect(event).not_to be_valid
        expect(event.errors[:abbreviation]).to be_present
      end

      it "allows multiple events with a blank abbreviation" do
        create(:event, abbreviation: "")
        expect(build(:event, abbreviation: "")).to be_valid
      end
    end

    describe "display template" do
      it "defaults to none" do
        expect(build(:event).template).to eq("none")
      end

      it "rejects an unknown template" do
        event = build(:event, template: "bogus")
        expect(event).not_to be_valid
        expect(event.errors[:template]).to be_present
      end

      it "accepts each known template" do
        Event::TEMPLATE_KEYS.each do |key|
          expect(build(:event, template: key)).to be_valid
        end
      end
    end

    describe "end date not before start date" do
      it "is invalid when the end date is before the start date" do
        event = build(:event, start_date: Time.zone.parse("2026-09-14 09:00"), end_date: Time.zone.parse("2026-09-13 17:00"))
        expect(event).not_to be_valid
        expect(event.errors[:end_date]).to include("can't be before the start date")
      end

      it "is valid when the end date is on the same day as the start date" do
        event = build(:event, start_date: Time.zone.parse("2026-09-14 09:00"), end_date: Time.zone.parse("2026-09-14 00:00"))
        expect(event).to be_valid
      end

      it "is valid when the end date is after the start date" do
        event = build(:event, start_date: Time.zone.parse("2026-09-14 09:00"), end_date: Time.zone.parse("2026-09-15 17:00"))
        expect(event).to be_valid
      end
    end
  end

  describe "destroying with form submissions" do
    it "is blocked and keeps the submission when the event has one" do
      event = create(:event)
      create(:form_submission, :with_event, event: event)

      expect(event.destroy).to be(false)
      expect(event.errors[:base]).to be_present
      expect(Event.exists?(event.id)).to be(true)
    end

    it "is allowed when the event has no submissions" do
      event = create(:event)

      expect(event.destroy).to be_truthy
      expect(Event.exists?(event.id)).to be(false)
    end
  end

  describe "destroying with money allocated" do
    let(:event) { create(:event, cost_cents: 10_000) }
    let(:registration) { create(:event_registration, event: event) }

    it "is blocked and keeps the registration when a payment is allocated to it" do
      allocation = create(:allocation, allocatable: registration, amount: 1_000)

      expect(event.destroy).to be(false)
      expect(event.errors[:base].to_sentence).to include("financial records")
      expect(EventRegistration.exists?(registration.id)).to be(true)
      expect(Allocation.exists?(allocation.id)).to be(true)
    end

    it "is blocked when a scholarship is allocated" do
      scholarship = create(:scholarship, recipient: registration.registrant, amount_cents: 10_000)
      create(:allocation, source: scholarship, allocatable: registration, amount: 10_000)

      expect(event.destroy).to be(false)
      expect(Event.exists?(event.id)).to be(true)
    end

    it "is blocked when only a CE registration holds the allocation" do
      ce = create(:continuing_education_registration, event_registration: registration)
      create(:allocation, allocatable: ce, amount: 1_000)

      expect(event.destroy).to be(false)
      expect(ContinuingEducationRegistration.exists?(ce.id)).to be(true)
    end

    it "is allowed when registrations hold no allocations" do
      registration

      expect(event.destroy).to be_truthy
      expect(EventRegistration.exists?(registration.id)).to be(false)
    end

    it "is allowed when another event holds the allocation" do
      registration
      create(:allocation, allocatable: create(:event_registration, event: create(:event, cost_cents: 10_000)), amount: 1_000)

      expect(event.destroy).to be_truthy
    end
  end

  describe "staff uniqueness on update" do
    it "rejects two staff rows for the same person added in one update" do
      event = create(:event)
      person = create(:person)
      event.update(event_staffs_attributes: {
        "0" => { person_id: person.id, title: "Lead" },
        "1" => { person_id: person.id, title: "Assistant" }
      })
      expect(event).to be_invalid
      expect(event.errors[:base]).to include("A person can only be added to the staff once.")
      expect(event.event_staffs.reload).to be_empty
    end

    it "allows distinct people in one update" do
      event = create(:event)
      expect(event.update(event_staffs_attributes: {
        "0" => { person_id: create(:person).id, title: "Lead" },
        "1" => { person_id: create(:person).id, title: "Assistant" }
      })).to be(true)
      expect(event.event_staffs.reload.count).to eq(2)
    end
  end

  describe ".of_kinds" do
    let!(:live) { create(:event, facilitator_training: true, on_demand: false) }
    let!(:on_demand) { create(:event, facilitator_training: true, on_demand: true) }
    let!(:other) { create(:event, facilitator_training: false) }

    it "narrows to the given kinds" do
      expect(described_class.of_kinds(%w[ live other ])).to contain_exactly(live, other)
      expect(described_class.of_kinds(%w[ on_demand ])).to contain_exactly(on_demand)
    end

    it "means every event when given none, every kind, or only unknown kinds" do
      expect(described_class.of_kinds([])).to include(live, on_demand, other)
      expect(described_class.of_kinds(Event::KINDS)).to include(live, on_demand, other)
      expect(described_class.of_kinds(%w[ bogus ])).to include(live, on_demand, other)
    end
  end

  describe "#starts_on" do
    # A training's date is a fact about the training, not about who's looking: an
    # admin in Hawaii and one in New York have to agree, or the dates they store and
    # the verdicts they anchor drift apart.
    it "reads the same calendar day whatever zone the reader is in" do
      event = create(:event, start_date: Time.utc(2026, 8, 14, 5, 0), end_date: Time.utc(2026, 8, 14, 17, 0))

      hawaii = Time.use_zone("Hawaii") { Event.find(event.id).starts_on }
      sydney = Time.use_zone("Sydney") { Event.find(event.id).starts_on }

      expect(hawaii).to eq(sydney)
      expect(hawaii).to eq(Date.new(2026, 8, 13))
    end

    it "is nil without a start date" do
      expect(build(:event, start_date: nil).starts_on).to be_nil
    end
  end

  describe "#linking_scenario" do
    it "maps on-demand and scheduled facilitator trainings, and every other event" do
      expect(build(:event, facilitator_training: true, on_demand: true).linking_scenario).to eq("on_demand")
      expect(build(:event, facilitator_training: true, on_demand: false).linking_scenario).to eq("facilitator_training")
      expect(build(:event, facilitator_training: false).linking_scenario).to eq("non_facilitator_training")
    end
  end

  describe "#multi_day?" do
    let(:pacific) { Time.find_zone(Event::PROGRAM_ZONE) }

    it "counts Pacific days, so an evening event stays one day in any reader's zone" do
      event = create(:event, start_date: pacific.local(2026, 9, 10, 9), end_date: pacific.local(2026, 9, 10, 22))

      expect(Time.use_zone("Eastern Time (US & Canada)") { Event.find(event.id).multi_day? }).to be(false)
    end

    it "is true when the event ends on a later Pacific day" do
      expect(build(:event, start_date: pacific.local(2026, 9, 10, 9), end_date: pacific.local(2026, 9, 11, 17)).multi_day?).to be(true)
    end

    it "is false without both dates" do
      expect(build(:event, start_date: nil).multi_day?).to be(false)
      expect(build(:event, end_date: nil).multi_day?).to be(false)
    end
  end

  describe "#day_count" do
    let(:pacific) { Time.find_zone(Event::PROGRAM_ZONE) }
    let(:evening_event) { create(:event, start_date: pacific.local(2026, 9, 10, 9), end_date: pacific.local(2026, 9, 10, 22)) }

    it "counts Pacific days, so an evening event is one day for a viewer whose zone ends it tomorrow" do
      expect(Time.use_zone("Eastern Time (US & Canada)") { Event.find(evening_event.id).day_count }).to eq(1)
    end

    it "doesn't call that evening event truncated for the same viewer" do
      expect(Time.use_zone("Eastern Time (US & Canada)") { Event.find(evening_event.id).event_dates_truncated? }).to be(false)
    end

    it "spans consecutive Pacific days, clamped to 5" do
      two_day = create(:event, start_date: pacific.local(2026, 9, 10, 9), end_date: pacific.local(2026, 9, 11, 17))
      week = create(:event, start_date: pacific.local(2026, 9, 10, 9), end_date: pacific.local(2026, 9, 17, 17))

      expect(Time.use_zone("Hawaii") { Event.find(two_day.id).day_count }).to eq(2)
      expect(week.day_count).to eq(5)
    end
  end

  describe "#date_title" do
    it "labels the event by date and title, without the time or parens" do
      event = build(:event, title: "Youth Creativity Day", start_date: Time.zone.local(2026, 9, 14, 14, 9))
      expect(event.date_title).to eq("2026-09-14 — Youth Creativity Day")
    end
  end

  describe ".in_year" do
    it "matches events by the calendar year of their start date" do
      in_year = create(:event, start_date: Time.zone.parse("2025-06-01 09:00"))
      other_year = create(:event, start_date: Time.zone.parse("2024-06-01 09:00"))
      expect(Event.in_year(2025)).to include(in_year)
      expect(Event.in_year(2025)).not_to include(other_year)
    end

    it "includes a same-day start time on Dec 31 (not just midnight)" do
      nye = create(:event, start_date: Time.zone.parse("2025-12-31 09:00"))
      expect(Event.in_year(2025)).to include(nye)
    end
  end

  describe "#facilitator_start_on" do
    let(:zone) { Time.find_zone(Event::PROGRAM_ZONE) }
    let(:event) do
      build(:event, facilitator_training: true, on_demand: true,
                    start_date: zone.local(2026, 1, 1, 9), end_date: zone.local(2026, 12, 31, 17))
    end

    it "is the attended day for on-demand, kept within the training" do
      expect(event.facilitator_start_on(marked_attended_on: Date.new(2026, 3, 3))).to eq(Date.new(2026, 3, 3))
      expect(event.facilitator_start_on(marked_attended_on: Date.new(2025, 12, 1))).to eq(Date.new(2026, 1, 1))
      expect(event.facilitator_start_on(marked_attended_on: Date.new(2027, 2, 1))).to eq(Date.new(2026, 12, 31))
    end

    it "is on-demand's end date until then, or its start when it has no end" do
      expect(event.facilitator_start_on).to eq(Date.new(2026, 12, 31))
      event.end_date = nil
      expect(event.facilitator_start_on).to eq(Date.new(2026, 1, 1))
    end

    it "is a live training's start date whatever the attendance" do
      event.on_demand = false
      expect(event.facilitator_start_on(marked_attended_on: Date.new(2026, 3, 3))).to eq(Date.new(2026, 1, 1))
    end
  end

  describe ".live and .on_demand" do
    it "partitions events by delivery format" do
      live = create(:event, on_demand: false)
      on_demand = create(:event, on_demand: true)
      expect(Event.live).to include(live)
      expect(Event.live).not_to include(on_demand)
      expect(Event.on_demand).to include(on_demand)
      expect(Event.on_demand).not_to include(live)
    end
  end

  describe ".upcoming" do
    it "includes an event starting today" do
      # start_date is a date column, so comparing against a time-of-day would
      # drop today's events at midnight.
      today = create(:event, start_date: Date.current)
      expect(Event.upcoming).to include(today)
    end

    it "excludes an event that already started" do
      past = create(:event, start_date: 1.day.ago)
      expect(Event.upcoming).not_to include(past)
    end
  end

  describe "#ended?" do
    it "returns true when end_date is in the past" do
      event = build(:event, end_date: 1.day.ago)
      expect(event.ended?).to be true
    end

    it "returns false when end_date is in the future" do
      event = build(:event, end_date: 1.day.from_now)
      expect(event.ended?).to be false
    end
  end

  describe "#certificate_category" do
    it "is :on_demand for an on-demand facilitator training" do
      event = build(:event, facilitator_training: true, on_demand: true)
      expect(event.certificate_category).to eq(:on_demand)
    end

    it "is :training for a live facilitator training" do
      event = build(:event, facilitator_training: true, on_demand: false)
      expect(event.certificate_category).to eq(:training)
    end

    it "is :other for a non-training event" do
      event = build(:event, facilitator_training: false)
      expect(event.certificate_category).to eq(:other)
    end
  end

  describe "#shown_as_card?" do
    it "is true for a published event that has not ended" do
      event = build(:event, :published, end_date: 1.day.from_now)
      expect(event.shown_as_card?).to be true
    end

    it "is true for a published event that ended within the last 12 months" do
      event = build(:event, :published, end_date: 11.months.ago)
      expect(event.shown_as_card?).to be true
    end

    it "is false for an unpublished event" do
      event = build(:event, :unpublished, end_date: 1.day.from_now)
      expect(event.shown_as_card?).to be false
    end

    it "is false for a published event that ended more than 12 months ago" do
      event = build(:event, :published, end_date: (12.months + 1.day).ago)
      expect(event.shown_as_card?).to be false
    end
  end

  describe "#videoconference_window_open?" do
    it "returns false more than 30 minutes before the start" do
      event = build(:event, start_date: 31.minutes.from_now, end_date: 2.hours.from_now)
      expect(event.videoconference_window_open?).to be false
    end

    it "returns true within 30 minutes before the start" do
      event = build(:event, start_date: 29.minutes.from_now, end_date: 2.hours.from_now)
      expect(event.videoconference_window_open?).to be true
    end

    it "returns true while the event is in progress" do
      event = build(:event, start_date: 1.hour.ago, end_date: 1.hour.from_now)
      expect(event.videoconference_window_open?).to be true
    end

    it "returns true within 30 minutes after the end" do
      event = build(:event, start_date: 2.hours.ago, end_date: 29.minutes.ago)
      expect(event.videoconference_window_open?).to be true
    end

    it "returns false more than 30 minutes after the end" do
      event = build(:event, start_date: 2.hours.ago, end_date: 31.minutes.ago)
      expect(event.videoconference_window_open?).to be false
    end
  end

  describe "#videoconference_details_visible?" do
    it "is visible when no videoconference callout has been materialized (nothing to gate on)" do
      event = create(:event, start_date: 8.days.from_now, end_date: 8.days.from_now + 2.hours)
      expect(event.videoconference_details_visible?).to be true
    end

    it "is gated while the materialized callout's drip date is still in the future" do
      event = create(:event, start_date: 6.days.from_now, end_date: 6.days.from_now + 2.hours)
      create(:registration_ticket_callout, event:, builtin_key: "videoconference",
        display_from: 2.days.from_now)

      expect(event.videoconference_details_visible?).to be false
    end

    it "is visible once the materialized callout's drip date has passed" do
      event = create(:event, start_date: 6.days.from_now, end_date: 6.days.from_now + 2.hours)
      create(:registration_ticket_callout, event:, builtin_key: "videoconference",
        display_from: 1.day.ago)

      expect(event.videoconference_details_visible?).to be true
    end

    it "is visible immediately when the callout's drip date has been cleared" do
      event = create(:event, start_date: 6.days.from_now, end_date: 6.days.from_now + 2.hours)
      create(:registration_ticket_callout, event:, builtin_key: "videoconference", display_from: nil)

      expect(event.videoconference_details_visible?).to be true
    end
  end

  describe "invite link" do
    it "gets a token when it becomes invite-only" do
      event = create(:event)
      expect(event.invite_token).to be_nil

      event.update!(invite_only: true)

      expect(event.invite_token).to be_present
    end

    it "keeps its token across saves" do
      event = create(:event, :invite_only)

      expect { event.update!(title: "Renamed") }.not_to change(event, :invite_token)
    end

    it "matches only its current token" do
      event = create(:event, :invite_only)
      old_token = event.invite_token

      event.reset_invite_link!

      expect(event.invite_token_matches?(old_token)).to be(false)
      expect(event.invite_token_matches?(event.invite_token)).to be(true)
      expect(event.invite_token_matches?(nil)).to be(false)
    end
  end

  describe ".featured and .publicly_featured" do
    it "leave out invite-only events" do
      listed = create(:event, :published, :featured, :publicly_visible, :publicly_featured)
      create(:event, :published, :featured, :publicly_visible, :publicly_featured, :invite_only)

      expect(Event.featured).to contain_exactly(listed)
      expect(Event.publicly_featured).to contain_exactly(listed)
    end
  end

  describe "#registerable?" do
    it "returns true when registration_close_date is in the future" do
      event = build(:event, published: true, registration_close_date: 5.days.from_now)
      expect(event.registerable?).to be true
    end

    it "returns true when registration_close_date is nil" do
      event = build(:event, published: true, registration_close_date: nil)
      expect(event.registerable?).to be true
    end

    it "returns false when registration_close_date is in the past" do
      event = build(:event, published: true, registration_close_date: 1.day.ago)
      expect(event.registerable?).to be false
    end

    it "returns true when unpublished but registration_close_date is in the future" do
      event = build(:event, published: false, registration_close_date: 5.days.from_now)
      expect(event.registerable?).to be true
    end

    it "returns true when unpublished and registration_close_date is nil" do
      event = build(:event, published: false, registration_close_date: nil)
      expect(event.registerable?).to be true
    end

    it "returns false when event has ended even with future registration_close_date" do
      event = build(:event, end_date: 1.day.ago, registration_close_date: 5.days.from_now)
      expect(event.registerable?).to be false
    end
  end

  describe "#active_registration_for" do
    let(:event) { create(:event) }
    let(:person) { create(:person) }

    it "returns nil when person is nil" do
      expect(event.active_registration_for(nil)).to be_nil
    end

    it "returns nil when person has no registration" do
      expect(event.active_registration_for(person)).to be_nil
    end

    it "returns the registration when person has an active registration" do
      reg = create(:event_registration, event: event, registrant: person, status: "registered")
      expect(event.active_registration_for(person)).to eq(reg)
    end

    it "returns nil when person has a cancelled registration" do
      create(:event_registration, event: event, registrant: person, status: "cancelled")
      expect(event.active_registration_for(person)).to be_nil
    end
  end

  describe "#actively_registered?" do
    let(:event) { create(:event) }
    let(:person) { create(:person) }

    it "returns false when person is nil" do
      expect(event.actively_registered?(nil)).to be false
    end

    it "returns true when person has an active registration" do
      create(:event_registration, event: event, registrant: person, status: "registered")
      expect(event.actively_registered?(person)).to be true
    end

    it "returns false when person has a cancelled registration" do
      create(:event_registration, event: event, registrant: person, status: "cancelled")
      expect(event.actively_registered?(person)).to be false
    end

    it "returns false when person has no registration" do
      expect(event.actively_registered?(person)).to be false
    end
  end

  describe "cost as virtual attribute of cost_cents" do
    let(:event) { create(:event, cost_cents: 5431) }

    describe "#cost" do
      it "represents cost in dollar amount" do
        expect(event.cost).to eq(54.31)
      end
    end

    describe "#cost=" do
      it "converts float cost in dollars to cost_cents field" do
        event.cost = 10.99
        expect(event.cost_cents).to eq(1099)
      end

      it "converts string cost in dollars to cost_cents field" do
        event.cost = "10.99"
        expect(event.cost_cents).to eq(1099)
      end
    end
  end

  describe "discount code" do
    describe "validations" do
      it "allows alphanumeric codes with hyphens and underscores" do
        event = build(:event, discount_code: "SAVE50-ABC_123")
        expect(event).to be_valid
      end

      it "allows blank codes" do
        event = build(:event, discount_code: "")
        expect(event).to be_valid
      end

      it "rejects codes with spaces" do
        event = build(:event, discount_code: "SAVE 50")
        expect(event).not_to be_valid
        expect(event.errors[:discount_code]).to be_present
      end

      it "rejects codes with URL-unsafe characters" do
        event = build(:event, discount_code: "SAVE?50&x=y")
        expect(event).not_to be_valid
        expect(event.errors[:discount_code]).to be_present
      end
    end

    describe "#discount_code?" do
      it "returns true when code and amount are present" do
        event = build(:event, discount_code: "SAVE50", discount_amount_cents: 2500)
        expect(event.discount_code?).to be true
      end

      it "returns false when code is blank" do
        event = build(:event, discount_code: nil, discount_amount_cents: 2500)
        expect(event.discount_code?).to be false
      end

      it "returns false when amount is zero" do
        event = build(:event, discount_code: "SAVE50", discount_amount_cents: 0)
        expect(event.discount_code?).to be false
      end
    end

    describe "#discount_amount" do
      it "converts cents to dollars" do
        event = build(:event, discount_amount_cents: 2500)
        expect(event.discount_amount).to eq(25.0)
      end

      it "returns nil when blank" do
        event = build(:event, discount_amount_cents: nil)
        expect(event.discount_amount).to be_nil
      end
    end

    describe "#discount_amount=" do
      it "converts dollar amount to cents" do
        event = build(:event)
        event.discount_amount = 25.0
        expect(event.discount_amount_cents).to eq(2500)
      end

      it "handles string input" do
        event = build(:event)
        event.discount_amount = "10.99"
        expect(event.discount_amount_cents).to eq(1099)
      end

      it "sets nil when blank" do
        event = build(:event)
        event.discount_amount = ""
        expect(event.discount_amount_cents).to be_nil
      end
    end
  end

  describe "#build_public_registration_form" do
    let!(:default_form) { create(:form, name: "Short Event Registration") }
    let!(:extended_form) { create(:form, name: "Extended Event Registration") }

    it "links the default registration form by default" do
      event = create(:event, public_registration_enabled: true)
      expect(event.event_forms.registration.exists?).to be true
      expect(event.registration_form).to eq(default_form)
    end

    it "links the extended registration form when title contains training" do
      event = create(:event, title: "Facilitator Training", public_registration_enabled: true)
      expect(event.event_forms.registration.exists?).to be true
      expect(event.registration_form).to eq(extended_form)
    end

    it "does not link a form when public_registration_enabled is false" do
      event = create(:event, public_registration_enabled: false)
      expect(event.event_forms.registration.exists?).to be false
    end

    it "links a form when toggled to true on update" do
      event = create(:event, public_registration_enabled: false)
      event.update!(public_registration_enabled: true)
      expect(event.event_forms.registration.exists?).to be true
      expect(event.registration_form).to eq(default_form)
    end

    it "does not duplicate the link if one already exists" do
      event = create(:event, public_registration_enabled: true)
      expect(event.event_forms.registration.count).to eq(1)

      event.update!(title: "Updated title")
      expect(event.event_forms.registration.count).to eq(1)
    end
  end

  describe "#registration_form" do
    it "returns the form linked with registration role" do
      form = create(:form, name: "My Registration")
      event = create(:event)
      create(:event_form, event: event, form: form, role: "registration")
      expect(event.registration_form).to eq(form)
    end

    it "returns nil when no registration form is linked" do
      event = create(:event)
      expect(event.registration_form).to be_nil
    end
  end

  describe "#registration_form_ids" do
    it "returns only the ids of forms linked with the registration role" do
      event = create(:event)
      registration_form = create(:form, name: "Registration")
      bulk_payment_form = create(:form, name: "Bulk payment")
      create(:event_form, event: event, form: registration_form, role: "registration")
      create(:event_form, event: event, form: bulk_payment_form, role: "bulk_payment")

      expect(event.registration_form_ids).to contain_exactly(registration_form.id)
    end

    it "returns an empty array when no registration form is linked" do
      event = create(:event)
      expect(event.registration_form_ids).to eq([])
    end
  end

  describe "#one_click_for_signed_in?" do
    it "is true when no registration form is linked" do
      event = create(:event)
      expect(event.one_click_for_signed_in?).to be true
    end

    it "is false when an empty registration form is linked" do
      form = create(:form, name: "Empty Registration")
      event = create(:event)
      create(:event_form, event: event, form: form, role: "registration")
      expect(event.one_click_for_signed_in?).to be false
    end

    it "is false when a registration form with fields is linked" do
      form = create(:form, :with_fields, name: "Real Registration")
      event = create(:event)
      create(:event_form, event: event, form: form, role: "registration")
      expect(event.one_click_for_signed_in?).to be false
    end

    it "is true when signed_in_one_click_enabled overrides a populated form" do
      form = create(:form, :with_fields, name: "Real Registration")
      event = create(:event, signed_in_one_click_enabled: true)
      create(:event_form, event: event, form: form, role: "registration")
      expect(event.one_click_for_signed_in?).to be true
    end
  end

  describe '.search_by_params' do
    let!(:art_event) { create(:event, title: 'Art Workshop Showcase', description: 'Annual art exhibition') }
    let!(:music_event) { create(:event, title: 'Music Therapy Session', description: 'Healing through music') }

    it 'returns all when no params' do
      results = Event.search_by_params({})
      expect(results).to include(art_event, music_event)
    end

    it 'filters by query matching title' do
      results = Event.search_by_params(query: 'Art Workshop')
      expect(results).to include(art_event)
      expect(results).not_to include(music_event)
    end

    it 'filters by query matching description' do
      results = Event.search_by_params(query: 'Healing')
      expect(results).to include(music_event)
      expect(results).not_to include(art_event)
    end

    it 'returns empty for non-matching query' do
      results = Event.search_by_params(query: 'nonexistent')
      expect(results).not_to include(art_event, music_event)
    end
  end

  describe "#ce_hours_cost (dollars)" do
    it "is nil when no cost is set" do
      expect(build(:event, ce_hours_cost_cents: nil).ce_hours_cost).to be_nil
    end

    it "reads the stored cost back in dollars" do
      expect(build(:event, ce_hours_cost_cents: 15_000).ce_hours_cost).to eq(150)
    end

    it "converts a dollar amount to cents on assignment" do
      expect(build(:event, ce_hours_cost: 150).ce_hours_cost_cents).to eq(15_000)
    end

    it "clears the cents when assigned blank" do
      expect(build(:event, ce_hours_cost: "").ce_hours_cost_cents).to be_nil
    end
  end

  describe "#ce_deadlines?" do
    it "is true when the event offers CE and has either deadline" do
      expect(build(:event, ce_hours_offered: 6, ce_hours_request_deadline: Date.current)).to be_ce_deadlines
      expect(build(:event, ce_hours_offered: 6, ce_payment_due_deadline: Time.current)).to be_ce_deadlines
    end

    it "is false without CE hours or without a deadline" do
      expect(build(:event, ce_hours_offered: nil, ce_hours_request_deadline: Date.current)).not_to be_ce_deadlines
      expect(build(:event, ce_hours_offered: 6)).not_to be_ce_deadlines
    end
  end

  describe "#ce_eligible?" do
    it "is true when the event offers a positive number of CE hours" do
      expect(build(:event, ce_hours_offered: 6)).to be_ce_eligible
    end

    it "is false when no CE hours are offered" do
      expect(build(:event, ce_hours_offered: nil)).not_to be_ce_eligible
    end

    it "is false when CE hours are zero" do
      expect(build(:event, ce_hours_offered: 0)).not_to be_ce_eligible
    end
  end

  describe "#facilitator_event_staffs" do
    let(:event) { create(:event) }

    it "returns only staff whose title names them a facilitator, case-insensitively" do
      lead = create(:event_staff, event: event, person: create(:person, first_name: "Rudy"), title: "Lead Facilitator")
      co = create(:event_staff, event: event, person: create(:person, first_name: "Kat"), title: "facilitator")
      create(:event_staff, event: event, person: create(:person, first_name: "Sam"), title: "Greeter")

      expect(event.facilitator_event_staffs).to contain_exactly(lead, co)
    end

    it "is empty when no staff are titled as facilitators" do
      create(:event_staff, event: event, title: "Greeter")

      expect(event.facilitator_event_staffs).to be_empty
    end
  end

  describe "ce_payment_due_deadline date/time fields" do
    it "merges the date and time inputs into the datetime column on save" do
      event = create(:event,
                     ce_payment_due_deadline_date: "2026-07-22",
                     ce_payment_due_deadline_time: "09:00")
      deadline = event.reload.ce_payment_due_deadline
      expect(deadline.in_time_zone(Time.zone).strftime("%Y-%m-%d %H:%M")).to eq("2026-07-22 09:00")
    end

    it "exposes the stored deadline back through the virtual date/time readers" do
      event = create(:event, ce_payment_due_deadline: Time.zone.local(2026, 7, 22, 9, 0))
      expect(event.ce_payment_due_deadline_date).to eq("2026-07-22")
      expect(event.ce_payment_due_deadline_time).to eq("09:00")
    end

    it "leaves the deadline nil when both inputs are blank" do
      event = create(:event, ce_payment_due_deadline_date: "", ce_payment_due_deadline_time: "")
      expect(event.reload.ce_payment_due_deadline).to be_nil
    end

    it "rejects a time entered without a date instead of saving a made-up date" do
      event = build(:event, ce_payment_due_deadline_date: "", ce_payment_due_deadline_time: "09:00")

      expect(event).not_to be_valid
      expect(event.errors[:ce_payment_due_deadline]).to eq([ "needs a date for the time entered" ])
      expect(event.ce_payment_due_deadline).to be_nil
    end

    it "keeps the typed time for the re-rendered form" do
      event = build(:event, ce_payment_due_deadline_date: "", ce_payment_due_deadline_time: "09:00")
      event.valid?

      expect(event.ce_payment_due_deadline_time).to eq("09:00")
    end

    it "reports a dateless start time once, as blank" do
      event = build(:event, start_date_date: "", start_date_time: "09:00")

      expect(event).not_to be_valid
      expect(event.errors[:start_date]).to eq([ "can't be blank" ])
    end
  end

  describe "#scholarship_eligible?" do
    it "is true when the event has a cost" do
      expect(build(:event, cost_cents: 1_000)).to be_scholarship_eligible
    end

    it "is true for a free event that offers a scholarship form" do
      event = create(:event, cost_cents: 0)
      create(:event_form, :scholarship, event: event)
      expect(event).to be_scholarship_eligible
    end

    it "is false for a free event with no scholarship form" do
      expect(create(:event, cost_cents: 0)).not_to be_scholarship_eligible
    end

    it "is false when the cost is unset and there is no scholarship form" do
      expect(create(:event, cost_cents: nil)).not_to be_scholarship_eligible
    end
  end

  describe "attendance sign-in window" do
    # A two-day training running 9:00am–4:00pm each day.
    let(:event) do
      create(:event,
        start_date: Time.zone.local(2026, 7, 23, 9, 0),
        end_date: Time.zone.local(2026, 7, 24, 16, 0),
        registration_close_date: Time.zone.local(2026, 7, 20, 9, 0))
    end

    describe "#event_dates" do
      it "lists each consecutive calendar day, inclusive" do
        expect(event.event_dates).to eq([ Date.new(2026, 7, 23), Date.new(2026, 7, 24) ])
      end

      it "is empty without a start date" do
        expect(build(:event, start_date: nil).event_dates).to eq([])
      end
    end

    describe "#event_dates_truncated?" do
      it "is false when the event fits inside the day cap" do
        expect(event.event_dates_truncated?).to be(false)
      end

      # day_count clamps to 5, so a longer training has days with no sign-in window,
      # no report column and no sheet row. Both surfaces warn off this.
      it "is true when the event runs past the last covered day" do
        event.update!(end_date: Time.zone.local(2026, 7, 30, 16, 0))
        expect(event.event_dates_truncated?).to be(true)
      end
    end

    describe "#daily_start_at / #daily_end_at" do
      it "applies the event's start/end time-of-day to each day" do
        day2 = Date.new(2026, 7, 24)
        expect(event.daily_start_at(day2)).to eq(Time.zone.local(2026, 7, 24, 9, 0))
        expect(event.daily_end_at(day2)).to eq(Time.zone.local(2026, 7, 24, 16, 0))
      end

      it "uses a day's own times when the event sets times per day" do
        create(:event_day, event: event, day_number: 2,
          starts_at: Time.zone.local(2026, 7, 24, 10, 30), ends_at: Time.zone.local(2026, 7, 24, 13, 0))
        event.reload

        expect(event.daily_start_at(Date.new(2026, 7, 24))).to eq(Time.zone.local(2026, 7, 24, 10, 30))
        expect(event.daily_end_at(Date.new(2026, 7, 24))).to eq(Time.zone.local(2026, 7, 24, 13, 0))
        expect(event.daily_start_at(Date.new(2026, 7, 23))).to eq(Time.zone.local(2026, 7, 23, 9, 0))
      end
    end

    describe "per-day times" do
      let(:days_attributes) do
        {
          "0" => { day_number: 1, start_time: "08:00", end_time: "12:00" },
          "1" => { day_number: 2, start_time: "10:00", end_time: "15:30" }
        }
      end

      it "saves each day's times on its date" do
        event.update!(custom_daily_times: "1", event_days_attributes: days_attributes)

        expect(event.reload.event_days.map { |day| [ day.starts_at, day.ends_at ] }).to eq([
          [ Time.zone.local(2026, 7, 23, 8, 0), Time.zone.local(2026, 7, 23, 12, 0) ],
          [ Time.zone.local(2026, 7, 24, 10, 0), Time.zone.local(2026, 7, 24, 15, 30) ]
        ])
      end

      it "makes day 1's start and the last day's end the event's start and end" do
        event.update!(custom_daily_times: "1", event_days_attributes: days_attributes)

        expect(event.reload.start_date).to eq(Time.zone.local(2026, 7, 23, 8, 0))
        expect(event.end_date).to eq(Time.zone.local(2026, 7, 24, 15, 30))
      end

      it "opens sign-in against each day's own start" do
        event.update!(custom_daily_times: "1", event_days_attributes: days_attributes)
        event.reload

        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 24, 9, 29))).to be(false)
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 24, 9, 30))).to be(true)
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 24, 15, 31))).to be(false)
      end

      it "removes the per-day times when turned off" do
        event.update!(custom_daily_times: "1", event_days_attributes: days_attributes)
        event.reload.update!(custom_daily_times: "0")

        expect(event.reload.event_days).to be_empty
        expect(event.custom_daily_times?).to be(false)
      end

      it "ignores submitted rows while turned off" do
        event.update!(custom_daily_times: "0", event_days_attributes: days_attributes)

        expect(event.reload.event_days).to be_empty
      end

      it "keeps each day's times when the event moves to new dates" do
        event.update!(custom_daily_times: "1", event_days_attributes: days_attributes)
        event.reload.update!(start_date_date: "2026-08-03", end_date_date: "2026-08-04")

        expect(event.reload.daily_start_at(Date.new(2026, 8, 4))).to eq(Time.zone.local(2026, 8, 4, 10, 0))
        expect(event.event_days.last.starts_at).to eq(Time.zone.local(2026, 8, 4, 10, 0))
      end

      it "drops days past the event's new last day" do
        three_day = create(:event, start_date: Time.zone.local(2026, 7, 23, 9, 0), end_date: Time.zone.local(2026, 7, 25, 16, 0))
        three_day.update!(custom_daily_times: "1", event_days_attributes: days_attributes.merge("2" => { day_number: 3, start_time: "09:00", end_time: "11:00" }))
        three_day.reload.update!(end_date_date: "2026-07-24")

        expect(three_day.reload.event_days.map(&:day_number)).to eq([ 1, 2 ])
      end

      it "rejects a day that ends before it starts" do
        bad = days_attributes.merge("1" => { day_number: 2, start_time: "15:00", end_time: "10:00" })

        expect(event.update(custom_daily_times: "1", event_days_attributes: bad)).to be(false)
        expect(event.errors.full_messages.join).to include("Day 2 must end after it starts.")
      end

      it "builds a row per day for the form, defaulting to the event's times" do
        rows = event.event_days_for_form

        expect(rows.map { |day| [ day.day_number, day.start_time, day.end_time ] }).to eq([ [ 1, "09:00", "16:00" ], [ 2, "09:00", "16:00" ] ])
      end
    end

    describe "#varying_daily_times?" do
      it "is false without per-day times" do
        expect(event.varying_daily_times?).to be(false)
      end

      it "is true when the days' hours differ" do
        create(:event_day, event: event, day_number: 2,
          starts_at: Time.zone.local(2026, 7, 24, 10, 0), ends_at: Time.zone.local(2026, 7, 24, 16, 0))

        expect(event.reload.varying_daily_times?).to be(true)
      end
    end

    describe "#attendance_sign_in_open?" do
      it "opens 30 minutes before a day's start" do
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 23, 8, 30))).to be(true)
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 23, 8, 29))).to be(false)
      end

      it "stays open through the day's end time" do
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 23, 16, 0))).to be(true)
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 23, 16, 1))).to be(false)
      end

      it "applies the same window to every event day" do
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 24, 9, 0))).to be(true)
      end

      it "is closed overnight between event days" do
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 23, 20, 0))).to be(false)
      end

      it "is closed on non-event days" do
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 25, 9, 0))).to be(false)
      end
    end

    # The event form's End time is optional, so end_date can land at midnight. With
    # no scheduled end to close the window against, the day stays open rather than
    # the window never opening at all.
    context "when the event has no end time" do
      let(:event) do
        create(:event,
          start_date: Time.zone.local(2026, 7, 23, 9, 0),
          end_date: Time.zone.local(2026, 7, 23),
          registration_close_date: Time.zone.local(2026, 7, 20, 9, 0))
      end

      it "has no scheduled daily end" do
        expect(event.daily_end_at(Date.new(2026, 7, 23))).to be_nil
      end

      it "keeps sign-in open for the rest of the event day" do
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 23, 8, 30))).to be(true)
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 23, 20, 0))).to be(true)
      end

      it "still closes sign-in outside the event's days" do
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 22, 20, 0))).to be(false)
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 24, 9, 0))).to be(false)
      end
    end

    describe "#next_attendance_sign_in_opens_at" do
      it "returns the first day's opening before the event" do
        expect(event.next_attendance_sign_in_opens_at(Time.zone.local(2026, 7, 23, 7, 0)))
          .to eq(Time.zone.local(2026, 7, 23, 8, 30))
      end

      it "skips to the next day's opening once the current window has opened" do
        expect(event.next_attendance_sign_in_opens_at(Time.zone.local(2026, 7, 23, 10, 0)))
          .to eq(Time.zone.local(2026, 7, 24, 8, 30))
      end

      it "is nil once the last day's window has opened" do
        expect(event.next_attendance_sign_in_opens_at(Time.zone.local(2026, 7, 24, 12, 0))).to be_nil
      end
    end

    describe "CE timesheet window" do
      it "opens 30 minutes before the start by default and stays open" do
        expect(event.ce_timesheet_opens_at).to eq(Time.zone.local(2026, 7, 23, 8, 30))
        expect(event.ce_timesheet_open?(Time.zone.local(2026, 7, 23, 8, 29))).to be(false)
        expect(event.ce_timesheet_open?(Time.zone.local(2026, 9, 1, 9, 0))).to be(true)
      end

      it "opens at the chosen offset from the event's start" do
        event.ce_timesheet_opens_offset_minutes = -1_440
        expect(event.ce_timesheet_opens_at).to eq(Time.zone.local(2026, 7, 22, 9, 0))
        expect(event.ce_timesheet_open?(Time.zone.local(2026, 7, 22, 8, 59))).to be(false)
        expect(event.ce_timesheet_open?(Time.zone.local(2026, 7, 22, 9, 0))).to be(true)
      end

      it "closes at the chosen close time" do
        event.ce_timesheet_closes_at = Time.zone.local(2026, 7, 31, 17, 0)
        expect(event.ce_timesheet_open?(Time.zone.local(2026, 7, 31, 16, 59))).to be(true)
        expect(event.ce_timesheet_open?(Time.zone.local(2026, 7, 31, 17, 0))).to be(false)
        expect(event.ce_timesheet_closed?(Time.zone.local(2026, 7, 31, 17, 0))).to be(true)
      end

      it "is never open when timesheets are turned off" do
        event.ce_timesheets_enabled = false
        expect(event.ce_timesheet_open?(Time.zone.local(2026, 7, 23, 10, 0))).to be(false)
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 23, 10, 0))).to be(false)
        expect(event.next_attendance_sign_in_opens_at(Time.zone.local(2026, 7, 23, 7, 0))).to be_nil
      end

      it "opens daily sign-in at the same offset from every day's start" do
        event.ce_timesheet_opens_offset_minutes = -60
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 23, 7, 59))).to be(false)
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 23, 8, 0))).to be(true)
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 24, 8, 0))).to be(true)
        expect(event.next_attendance_sign_in_opens_at(Time.zone.local(2026, 7, 23, 10, 0)))
          .to eq(Time.zone.local(2026, 7, 24, 8, 0))
      end

      it "holds daily sign-in until after the start for a later opening" do
        event.ce_timesheet_opens_offset_minutes = 60
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 23, 9, 30))).to be(false)
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 23, 10, 0))).to be(true)
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 24, 9, 30))).to be(false)
        expect(event.next_attendance_sign_in_opens_at(Time.zone.local(2026, 7, 23, 7, 0)))
          .to eq(Time.zone.local(2026, 7, 23, 10, 0))
      end

      it "opens daily sign-in at midnight when the offset reaches past the day" do
        event.ce_timesheet_opens_offset_minutes = -1_440
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 22, 23, 59))).to be(false)
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 23, 0, 0))).to be(true)
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 24, 0, 0))).to be(true)
      end

      it "has no daily sign-in when the timesheet opens a day after the start" do
        event.ce_timesheet_opens_offset_minutes = 1_440
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 24, 10, 0))).to be(false)
        expect(event.next_attendance_sign_in_opens_at(Time.zone.local(2026, 7, 20, 0, 0))).to be_nil
      end

      it "ends daily sign-in when the timesheet closes" do
        event.ce_timesheet_closes_at = Time.zone.local(2026, 7, 23, 12, 0)
        expect(event.attendance_sign_in_open?(Time.zone.local(2026, 7, 23, 12, 30))).to be(false)
        expect(event.next_attendance_sign_in_opens_at(Time.zone.local(2026, 7, 23, 10, 0))).to be_nil
      end

      it "rejects an opening offset that isn't offered" do
        event.ce_timesheet_opens_offset_minutes = 17
        expect(event).not_to be_valid
        expect(event.errors[:ce_timesheet_opens_offset_minutes]).to be_present
      end

      it "rejects a close time before the timesheet opens" do
        event.ce_timesheet_opens_offset_minutes = 0
        event.ce_timesheet_closes_at_date = "2026-07-22"
        event.ce_timesheet_closes_at_time = "17:00"
        expect(event).not_to be_valid
        expect(event.errors[:ce_timesheet_closes_at]).to include("must be after the timesheet opens")
      end

      it "builds the close time from the date and time inputs" do
        event.update!(ce_timesheet_closes_at_date: "2026-07-31", ce_timesheet_closes_at_time: "17:00")
        expect(event.reload.ce_timesheet_closes_at).to eq(Time.zone.local(2026, 7, 31, 17, 0))
      end
    end
  end
end
