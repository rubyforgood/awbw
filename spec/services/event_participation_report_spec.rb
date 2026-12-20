require "rails_helper"

RSpec.describe EventParticipationReport do
  describe "per-event outcome counts" do
    subject(:report) { described_class.new([ event ]) }

    let(:event) { create(:event) }

    before do
      create(:event_registration, event: event, status: "attended")
      create(:event_registration, event: event, status: "attended")
      create(:event_registration, event: event, status: "incomplete_attendance")
      create(:event_registration, event: event, status: "no_show")
      create(:event_registration, event: event, status: "cancelled")
      create(:event_registration, event: event, status: "registered")
    end

    let(:row) { report.rows.first }

    it "counts each outcome by status" do
      expect(row.attended_seats).to eq(2)
      expect(row.count_for("incomplete_attendance")).to eq(1)
      expect(row.count_for("no_show")).to eq(1)
      expect(row.count_for("cancelled")).to eq(1)
      expect(row.count_for("registered")).to eq(1)
      expect(row.count_for("transferred_out")).to eq(0)
    end

    it "counts registrations still registered after their event ended as unreconciled" do
      upcoming = create(:event, start_date: 1.week.from_now, end_date: 8.days.from_now)
      create(:event_registration, event: upcoming, status: "registered")
      event.update!(start_date: 3.days.ago, end_date: 2.days.ago)
      create(:event_registration, event: event, status: "registered").update!(status: "transferred_out")

      report = described_class.new([ event, upcoming ])
      expect(report.rows.map { |row| row.unreconciled_count_for("registered") }).to eq([ 1, 0 ])
      expect(report.unreconciled_count_for("registered")).to eq(1)
    end

    it "counts partial attendances at an ended event as unreconciled unless they transferred in or out" do
      upcoming = create(:event, start_date: 1.week.from_now, end_date: 8.days.from_now)
      create(:event_registration, event: upcoming, status: "incomplete_attendance")
      event.update!(start_date: 3.days.ago, end_date: 2.days.ago)
      create(:event_registration, event: event, status: "incomplete_attendance").update!(status: "transferred_out")
      create(:event_registration, event: event, status: "incomplete_attendance", transferred_from_registration: create(:event_registration))

      report = described_class.new([ event, upcoming ])
      expect(report.rows.map { |row| row.unreconciled_count_for("incomplete_attendance") }).to eq([ 1, 0 ])
      expect(report.unreconciled_count_for("incomplete_attendance")).to eq(1)
      expect(report.unreconciled_count_for("no_show")).to eq(0)
    end

    it "totals every registration regardless of outcome" do
      expect(row.total_registrations).to eq(6)
    end

    context "when a partial attendance, a no-show and a cancellation transferred out" do
      before do
        create(:event_registration, event: event, status: "cancelled").update!(status: "transferred_out")
        create(:event_registration, event: event, status: "no_show").update!(status: "transferred_out")
        create(:event_registration, event: event, status: "incomplete_attendance").update!(status: "transferred_out")
        create(:event_registration, event: event, status: "registered").update!(status: "transferred_out")
      end

      it "counts them under their outcome and transferred out, never as attended" do
        expect(row.count_for("incomplete_attendance")).to eq(2)
        expect(row.count_for("no_show")).to eq(2)
        expect(row.count_for("cancelled")).to eq(2)
        expect(row.count_for("transferred_out")).to eq(4)
        expect(row.attended_seats).to eq(2)
      end

      it "counts once across the five outcomes and the chart" do
        expect(row.total_registrations).to eq(10)
        expect(row.count_for("registered")).to eq(2)
        expect(EventRegistration::OUTCOME_LABELS.keys.sum { |outcome| row.count_for(outcome) }).to eq(10)
        expect(report.chart_series.sum { |series| series[:data].sum(&:last) }).to eq(10)
      end

      it "stacks each transfer out under its earlier outcome, or as registered" do
        chart_counts = report.chart_series.to_h { |series| [ series[:name], series[:data].sum(&:last) ] }
        expect(chart_counts).to include("Registered" => 2, "Cancelled" => 2, "Partial" => 2, "No show" => 2)
      end

      it "counts transfers in from the transfer link, outside every total" do
        create(:event_registration, event: event, status: "attended", transferred_from_registration: create(:event_registration))
        expect(row.count_for("transferred_in")).to eq(1)
        expect(report.featured_year.count_for("transferred_in")).to eq(1)
        expect(row.count_for("transferred_in")).to eq(EventRegistration.where(event: event).attendance_status("transferred_in").count)
        expect(row.total_registrations).to eq(11)
        expect(report.chart_series.sum { |series| series[:data].sum(&:last) }).to eq(11)
      end

      it "splits transfers out and in by outcome, adding up to the transfer totals" do
        create(:event_registration, event: event, status: "attended", transferred_from_registration: create(:event_registration))
        [ row, report ].each do |source|
          expect(EventRegistration::OUTCOME_LABELS.keys.index_with { |outcome| source.transferred_out_count_for(outcome) })
            .to eq("attended" => 0, "incomplete_attendance" => 1, "no_show" => 1, "cancelled" => 1, "registered" => 1)
          expect(source.transferred_in_count_for("attended")).to eq(1)
          expect(source.count_for("transferred_out")).to eq(4)
          expect(source.count_for("transferred_in")).to eq(1)
        end
      end

      it "matches what each bucket's attendees link lists" do
        registrations = EventRegistration.where(event: event)
        (EventRegistration::OUTCOME_LABELS.keys + %w[transferred_in transferred_out]).each do |filter|
          expect(registrations.attendance_status(filter).count).to eq(row.count_for(filter)), filter
        end
      end
    end

    it "treats attended seats as unique people for a single event" do
      expect(row.unique_people).to eq(row.attended_seats)
    end
  end

  describe "unique people vs seats across events" do
    let(:person) { create(:person) }
    let(:event_a) { create(:event, start_date: Date.new(2026, 3, 1)) }
    let(:event_b) { create(:event, start_date: Date.new(2026, 6, 1)) }

    subject(:report) { described_class.new([ event_a, event_b ], current_year: 2026) }

    before do
      # The same person completes both trainings in 2026: two attended seats,
      # but one person trained.
      create(:event_registration, event: event_a, registrant: person, status: "attended")
      create(:event_registration, event: event_b, registrant: person, status: "attended")
      create(:event_registration, event: event_b, status: "attended")
    end

    it "sums attended seats additively" do
      expect(report.attended_seats).to eq(3)
    end

    it "counts unique people distinctly, not by summing rows" do
      expect(report.unique_people).to eq(2)
    end

    it "counts unique people per year distinctly in the subtotal" do
      year = report.years.first
      expect(year.year).to eq(2026)
      expect(year.attended_seats).to eq(3)
      expect(year.unique_people).to eq(2)
    end
  end

  describe "#outcome" do
    let(:person_both) { create(:person) }
    let(:training) { create(:event, facilitator_training: true, start_date: Date.new(2026, 4, 1)) }
    let(:webinar) { create(:event, facilitator_training: false, start_date: Date.new(2026, 4, 1)) }

    subject(:report) { described_class.new([ training, webinar ], current_year: 2026) }

    before do
      create(:event_registration, event: training, registrant: person_both, status: "attended")
      create(:event_registration, event: webinar, registrant: person_both, status: "attended")
      create(:event_registration, event: training, status: "attended")
      create(:event_registration, event: training, status: "no_show")
      create(:event_registration, event: webinar, status: "registered")
    end

    it "counts attended registrations and people by default, a cross-attender on each side" do
      outcome = report.outcome

      expect(outcome.registrations).to eq(total: 3, trainings: 2, non_trainings: 1)
      expect(outcome.people).to eq(total: 2, trainings: 2, non_trainings: 1)
      expect(outcome.person_ids).to include(person_both.id)
    end

    it "counts the chosen outcome, or every registration with its inactive share" do
      expect(report.outcome(attendance_status: "no_show").registrations[:total]).to eq(1)

      everything = report.outcome(attendance_status: EventRegistration::FILTER_ALL)
      expect(everything.registrations[:total]).to eq(5)
      expect(everything.inactive_registrations).to eq(1)
    end

    it "counts active registrations with the inactive alongside for the headline" do
      active = report.active_outcome

      expect(active.registrations).to eq(total: 4, trainings: 2, non_trainings: 2)
      expect(active.inactive_registrations).to eq(1)
    end

    it "narrows to a calendar year" do
      older = create(:event, facilitator_training: true, start_date: Date.new(2025, 4, 1))
      create(:event_registration, event: older, status: "attended")
      scoped = described_class.new([ training, webinar, older ], current_year: 2026)

      expect(scoped.outcome.people[:trainings]).to eq(3)
      expect(scoped.outcome(year: 2026).people[:trainings]).to eq(2)
    end
  end

  describe "#demographics" do
    let(:event) { create(:event, start_date: Date.new(2026, 5, 1)) }
    let(:person) { create(:person) }

    subject(:report) { described_class.new([ event ], current_year: 2026) }

    let(:organization) { create(:organization) }

    before do
      registration = create(:event_registration, event: event, registrant: person, status: "attended")
      create(:event_registration_organization, event_registration: registration, organization: organization)
      create(:sectorable_item, sectorable: person, sector: create(:sector))
      create(:address, addressable: person, city: "Fresno", state: "CA", country: "US")
      create(:address, addressable: organization, city: "Los Angeles")
    end

    it "counts distinct orgs, sectors, states and countries via registrants" do
      reach = report.demographics
      expect(reach.organizations).to eq(1)
      expect(reach.sectors).to eq(1)
      expect(reach.states).to eq(1)
      expect(reach.countries).to eq(1)
    end

    it "counts states, countries, and cities where registrants work, else live" do
      worker = create(:person)
      create(:event_registration, event: event, registrant: worker, status: "attended")
      create(:affiliation, person: worker, organization: organization)
      organization.addresses.first.update!(state: "NV", country: "Canada")

      reach = report.demographics
      expect(reach.states).to eq(2)
      expect(reach.countries).to eq(2)
      expect(reach.cities).to eq(2)
    end

    it "counts the registrants with the chosen attendance outcome, attended by default" do
      cancelled = create(:event_registration, event: event, registrant: create(:person), status: "cancelled")
      create(:event_registration_organization, event_registration: cancelled, organization: create(:organization))

      expect(report.demographics.organizations).to eq(1)
      expect(report.demographics(attendance_status: "cancelled").organizations).to eq(1)
      expect(report.demographics(attendance_status: EventRegistration::FILTER_ALL).organizations).to eq(2)
    end
  end

  describe "#period_scope" do
    let(:this_year) { create(:event, start_date: Date.new(2026, 5, 1)) }
    let(:last_year) { create(:event, start_date: Date.new(2025, 5, 1)) }

    subject(:report) { described_class.new([ this_year, last_year ], current_year: 2026) }

    before do
      create(:event_registration, event: this_year, status: "attended")
      create(:event_registration, event: last_year, status: "attended")
      create(:event_registration, event: last_year, status: "attended")
    end

    it "resolves this year to the current year's group" do
      period = report.period_scope("this_year")
      expect(period.label).to eq("2026")
      expect(period.year).to eq(2026)
      expect(period.metrics.unique_people).to eq(1)
    end

    it "resolves last year to the prior year's group" do
      period = report.period_scope("last_year")
      expect(period.label).to eq("2025")
      expect(period.metrics.unique_people).to eq(2)
    end

    it "resolves all time to the whole report" do
      period = report.period_scope("all_time")
      expect(period.label).to eq("All time")
      expect(period.year).to be_nil
      expect(period.metrics).to eq(report)
      expect(period.metrics.unique_people).to eq(3)
    end

    it "yields a zeroed group for a year with no events" do
      period = report.period_scope("this_year", current_year: 2030)
      expect(period.label).to eq("2030")
      expect(period.metrics.unique_people).to eq(0)
      expect(period.metrics.total_registrations).to eq(0)
    end
  end

  describe "grouping over time" do
    let(:e2024) { create(:event, start_date: Date.new(2024, 5, 1)) }
    let(:e2025) { create(:event, start_date: Date.new(2025, 5, 1)) }
    let(:e2026) { create(:event, start_date: Date.new(2026, 5, 1)) }

    subject(:report) { described_class.new([ e2026, e2024, e2025 ], current_year: 2026) }

    it "groups events by calendar year, newest first, flagging the current year" do
      expect(report.years.map(&:year)).to eq([ 2026, 2025, 2024 ])
      expect(report.years.first.in_progress).to be(true)
      expect(report.years.last.in_progress).to be(false)
    end

    it "aggregates all events when no year is featured (all-time), with no prior delta" do
      expect(report.featured_year.year).to be_nil
      expect(report.prior_year).to be_nil
    end

    it "features an explicit year when given" do
      scoped = described_class.new([ e2026, e2024, e2025 ], current_year: 2026, featured_year: 2024)
      expect(scoped.featured_year.year).to eq(2024)
      expect(scoped.prior_year).to be_nil
    end

    it "builds an oldest-to-newest series covering every status" do
      series = report.chart_series
      expect(series.map { |s| s[:name] }).to eq(
        [ "Attended", "Partial", "No show", "Cancelled", "Registered" ]
      )
      expect(series.first[:data].map(&:first)).to eq(%w[2024 2025 2026])
      expect(described_class::OUTCOME_COLORS.values.uniq.size).to eq(series.size)
    end
  end

  describe ".chart_key" do
    it "pairs each outcome with its bar color" do
      key = described_class.chart_key
      expect(key.map(&:first)).to eq([ "Attended", "Partial", "No show", "Cancelled", "Registered" ])
      expect(key.map(&:last)).to eq(described_class::OUTCOME_COLORS.values)
    end
  end

  describe "an empty report" do
    subject(:report) { described_class.new([]) }

    it "has no rows and reports zero people" do
      expect(report.any?).to be(false)
      expect(report.unique_people).to eq(0)
    end
  end
end
