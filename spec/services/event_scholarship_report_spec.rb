require "rails_helper"

RSpec.describe EventScholarshipReport do
  # The report reads (decorated) events, mirroring what the controller passes.
  def report_for(events, **opts)
    described_class.new(events.map(&:decorate), **opts)
  end

  describe "per-training columns" do
    subject(:report) { report_for([ event ]) }

    let(:event) { create(:event, facilitator_training: true, cost_cents: 50_000, start_date: Date.new(2025, 3, 1)) }
    let(:person1) { create(:person) }
    let(:person2) { create(:person) }
    let(:person3) { create(:person) }

    let!(:reg1) { create(:event_registration, event: event, registrant: person1, status: "attended") }
    let!(:reg2) { create(:event_registration, event: event, registrant: person2, status: "attended") }
    let!(:reg3) { create(:event_registration, event: event, registrant: person3, status: "registered") }

    before do
      external = create(:scholarship, recipient: person1, amount_cents: 4_000, grant: create(:grant))
      create(:allocation, source: external, allocatable: reg1, amount: 4_000)

      comped = create(:scholarship, recipient: person2, amount_cents: 2_000, grant: nil)
      create(:allocation, source: comped, allocatable: reg2, amount: 2_000)
    end

    let(:column) { report.years.first.columns.first }

    it "splits scholarship dollars into funded (external grant) vs unfunded" do
      expect(column.funded_cents).to eq(4_000)
      expect(column.unfunded_cents).to eq(2_000)
      expect(column.scholarship_cents).to eq(6_000)
    end

    it "splits scholarship award counts into funded vs unfunded" do
      expect(column.funded_count).to eq(1)
      expect(column.unfunded_count).to eq(1)
      expect(column.scholarship_count).to eq(2)
    end

    it "counts only attended registrations as trainees" do
      # reg1 + reg2 are attended; reg3 is only registered.
      expect(column.attended_count).to eq(2)
    end

    it "labels the column from the event" do
      expect(column.label).to eq(event.decorate.compact_label)
    end
  end

  describe "AWBW-donated grants count as unfunded" do
    subject(:report) { report_for([ event ]) }

    let(:event) { create(:event, facilitator_training: true, cost_cents: 50_000, start_date: Date.new(2025, 3, 1)) }
    let(:person) { create(:person) }
    let!(:reg) { create(:event_registration, event: event, registrant: person, status: "attended") }

    before do
      awbw = create(:organization, name: "A Window Between Worlds")
      awbw_grant = create(:grant, funder: awbw)
      award = create(:scholarship, recipient: person, amount_cents: 3_000, grant: awbw_grant)
      create(:allocation, source: award, allocatable: reg, amount: 3_000)
    end

    let(:column) { report.years.first.columns.first }

    it "treats a grant the org donated to itself as unfunded, not funded" do
      expect(column.funded_cents).to eq(0)
      expect(column.unfunded_cents).to eq(3_000)
      expect(column.funded_count).to eq(0)
      expect(column.unfunded_count).to eq(1)
    end
  end

  describe "funder scoping" do
    let(:event) { create(:event, facilitator_training: true, cost_cents: 50_000, start_date: Date.new(2025, 3, 1)) }
    let(:funder) { create(:organization, name: "Community Trust") }
    let(:person1) { create(:person) }
    let(:person2) { create(:person) }

    before do
      reg1 = create(:event_registration, event: event, registrant: person1, status: "attended")
      reg2 = create(:event_registration, event: event, registrant: person2, status: "attended")

      from_funder = create(:scholarship, recipient: person1, amount_cents: 4_000, grant: create(:grant, funder: funder))
      create(:allocation, source: from_funder, allocatable: reg1, amount: 4_000)

      other = create(:scholarship, recipient: person2, amount_cents: 2_000, grant: create(:grant))
      create(:allocation, source: other, allocatable: reg2, amount: 2_000)
    end

    it "scopes scholarship figures to the given funder" do
      report = described_class.new([ event.decorate ], funder: funder)
      column = report.years.first.columns.first
      expect(column.scholarship_cents).to eq(4_000)
      expect(column.scholarship_count).to eq(1)
    end

    it "scopes scholarship figures to one grant" do
      report = described_class.new([ event.decorate ], grant: Grant.find_by(funder: funder))
      expect(report.years.first.columns.first.scholarship_cents).to eq(4_000)
    end

    it "counts every funder's scholarships when unscoped" do
      report = described_class.new([ event.decorate ])
      expect(report.years.first.columns.first.scholarship_cents).to eq(6_000)
    end
  end

  describe "organizations with scholarships" do
    let(:event) { create(:event, facilitator_training: true, cost_cents: 50_000, start_date: Date.new(2025, 3, 1)) }
    let(:org_b) { create(:organization, name: "Bravo Program") }
    let(:org_a) { create(:organization, name: "Alpha Program") }
    let(:person1) { create(:person) }
    let(:person2) { create(:person) }
    let(:person3) { create(:person) }

    before do
      create(:address, addressable: org_a, city: "Springfield", state: "IL")
      reg1 = create(:event_registration, event: event, registrant: person1, status: "attended")
      reg2 = create(:event_registration, event: event, registrant: person2, status: "attended")
      reg3 = create(:event_registration, event: event, registrant: person3, status: "attended")
      create(:event_registration_organization, event_registration: reg1, organization: org_a)
      create(:event_registration_organization, event_registration: reg2, organization: org_a)
      create(:event_registration_organization, event_registration: reg2, organization: org_b)

      funded = create(:scholarship, recipient: person1, amount_cents: 4_000, grant: create(:grant))
      create(:allocation, source: funded, allocatable: reg1, amount: 4_000)
      unfunded = create(:scholarship, recipient: person2, amount_cents: 2_000, grant: nil)
      create(:allocation, source: unfunded, allocatable: reg2, amount: 2_000)
      unlinked = create(:scholarship, recipient: person3, amount_cents: 1_000, grant: nil)
      create(:allocation, source: unlinked, allocatable: reg3, amount: 1_000)
    end

    subject(:report) { described_class.new([ event.decorate ]) }

    it "lists each organization name-sorted with its location" do
      expect(report.organization_rows.map { |row| row.organization.name }).to eq([ "Alpha Program", "Bravo Program" ])
      expect(report.organization_rows.first.locations).to eq([ "Springfield, IL" ])
    end

    it "falls back to every active org address, uniqued, when no recipient affiliation names one" do
      create(:address, addressable: org_a, city: "Springfield", state: "IL")
      create(:address, addressable: org_a, city: "Peoria", state: "IL")
      create(:address, addressable: org_a, city: "Closed", state: "IL", inactive: true)

      expect(report.organization_rows.first.locations).to eq([ "Peoria, IL", "Springfield, IL" ])
    end

    it "adds the org's active addresses for an affiliation with no address picked" do
      site = create(:address, addressable: org_a, city: "Peoria", state: "IL")
      create(:address, addressable: org_a, city: "Closed", state: "IL", inactive: true)
      create(:affiliation, :facilitator, person: person1, organization: org_a, organization_address: site)
      create(:affiliation, :facilitator, person: person2, organization: org_a, organization_address: nil)

      expect(report.organization_rows.first.locations).to eq([ "Peoria, IL", "Springfield, IL" ])
    end

    it "keeps a picked address even after it's made inactive" do
      site = create(:address, addressable: org_a, city: "Peoria", state: "IL")
      create(:affiliation, :facilitator, person: person1, organization: org_a, organization_address: site)
      site.update!(inactive: true)

      expect(report.organization_rows.first.locations).to eq([ "Peoria, IL" ])
    end

    it "prefers the org addresses on the recipients' affiliations" do
      site = create(:address, addressable: org_a, city: "Peoria", state: "IL")
      create(:affiliation, :facilitator, person: person1, organization: org_a, organization_address: site)
      # Another person's affiliation doesn't count — only the credited recipients'.
      elsewhere = create(:address, addressable: org_a, city: "Joliet", state: "IL")
      create(:affiliation, :facilitator, person: create(:person), organization: org_a, organization_address: elsewhere)

      expect(report.organization_rows.first.locations).to eq([ "Peoria, IL" ])
    end

    context "affiliation timeframe" do
      let(:event) { create(:event, facilitator_training: true, cost_cents: 50_000, start_date: Date.new(2025, 3, 1), end_date: Date.new(2025, 3, 2)) }
      let(:site) { create(:address, addressable: org_a, city: "Peoria", state: "IL") }

      it "counts a facilitator affiliation in effect during the training, even one since ended" do
        create(:affiliation, :facilitator, person: person1, organization: org_a, organization_address: site,
          start_date: Date.new(2024, 1, 1), end_date: Date.new(2025, 6, 1), inactive: true)

        expect(report.organization_rows.first.locations).to eq([ "Peoria, IL" ])
      end

      it "skips one that ended before the report's timeframe, falling back to the org's addresses" do
        create(:affiliation, :facilitator, person: person1, organization: org_a, organization_address: site,
          start_date: Date.new(2020, 1, 1), end_date: Date.new(2021, 1, 1), inactive: true)

        expect(report.organization_rows.first.locations).to eq([ "Peoria, IL", "Springfield, IL" ])
      end

      it "skips one that starts after the report's timeframe" do
        create(:affiliation, :facilitator, person: person1, organization: org_a, organization_address: site,
          start_date: Date.new(2026, 1, 1), end_date: Date.new(2026, 12, 31))

        expect(report.organization_rows.first.locations).to eq([ "Peoria, IL", "Springfield, IL" ])
      end

      it "uses the selected year as the timeframe" do
        create(:affiliation, :facilitator, person: person1, organization: org_a, organization_address: site,
          start_date: Date.new(2025, 11, 1), end_date: Date.new(2025, 12, 31))

        all_time = described_class.new([ event.decorate ])
        year = described_class.new([ event.decorate ], featured_year: 2025)
        expect(all_time.organization_rows.first.locations).to eq([ "Peoria, IL", "Springfield, IL" ])
        expect(year.organization_rows.first.locations).to eq([ "Peoria, IL" ])
      end
    end

    it "ignores the recipients' job (non-facilitator) affiliations" do
      site = create(:address, addressable: org_a, city: "Peoria", state: "IL")
      create(:affiliation, :facilitator, person: person1, organization: org_a, organization_address: site)
      office = create(:address, addressable: org_a, city: "Chicago", state: "IL")
      create(:affiliation, person: person2, organization: org_a, organization_address: office, type: "job", title: "Program Director")

      expect(report.organization_rows.first.locations).to eq([ "Peoria, IL" ])
    end

    it "splits each organization's dollars and counts its recipients and awards" do
      alpha = report.organization_rows.first
      expect(alpha.funded_cents).to eq(4_000)
      expect(alpha.unfunded_cents).to eq(2_000)
      expect(alpha.scholarship_cents).to eq(6_000)
      expect(alpha.award_count).to eq(2)
      expect(alpha.recipient_count).to eq(2)
    end

    it "credits a registration linked to several organizations to each" do
      bravo = report.organization_rows.last
      expect(bravo.unfunded_cents).to eq(2_000)
      expect(bravo.recipient_count).to eq(1)
    end

    it "summarizes scholarships on registrations with no linked organization" do
      expect(report.unaffiliated_scholarships.scholarship_cents).to eq(1_000)
      expect(report.unaffiliated_scholarships.recipient_count).to eq(1)
    end

    it "follows the funder filter" do
      scoped = described_class.new([ event.decorate ], funder: create(:organization))
      expect(scoped.organization_rows).to be_empty
      expect(scoped.unaffiliated_scholarships).to be_nil
    end
  end

  describe "attendance split by delivery format" do
    let(:scheduled) { create(:event, facilitator_training: true, on_demand: false, start_date: Date.new(2025, 3, 1)) }
    let(:on_demand) { create(:event, facilitator_training: true, on_demand: true, start_date: Date.new(2025, 7, 1)) }

    subject(:report) { report_for([ scheduled, on_demand ]) }

    before do
      2.times { create(:event_registration, event: scheduled, registrant: create(:person), status: "attended") }
      create(:event_registration, event: scheduled, registrant: create(:person), status: "no_show")
      3.times { create(:event_registration, event: on_demand, registrant: create(:person), status: "attended") }
    end

    let(:group) { report.years.first }

    it "totals attended trainees under Live (scheduled) vs On-demand" do
      expect(group.live_attended_count).to eq(2)
      expect(group.on_demand_attended_count).to eq(3)
    end

    it "sums both formats into the overall attended total (no-shows excluded)" do
      expect(group.attended_count).to eq(5)
    end
  end

  describe "recipients who attended (distinct people, not seats)" do
    let(:scheduled) { create(:event, facilitator_training: true, on_demand: false, start_date: Date.new(2025, 3, 1)) }
    let(:on_demand) { create(:event, facilitator_training: true, on_demand: true, start_date: Date.new(2025, 7, 1)) }
    let(:recipient) { create(:person) }

    subject(:report) { report_for([ scheduled, on_demand ]) }

    before do
      # One recipient attends both trainings, holding a scholarship on each.
      [ scheduled, on_demand ].each do |event|
        reg = create(:event_registration, event: event, registrant: recipient, status: "attended")
        award = create(:scholarship, recipient: recipient, amount_cents: 1_000, grant: create(:grant))
        create(:allocation, source: award, allocatable: reg, amount: 1_000)
      end

      # Attended the scheduled training but holds no scholarship — not a recipient.
      create(:event_registration, event: scheduled, registrant: create(:person), status: "attended")

      # Holds a scholarship but only registered (didn't attend) — excluded.
      registered = create(:person)
      reg = create(:event_registration, event: scheduled, registrant: registered, status: "registered")
      award = create(:scholarship, recipient: registered, amount_cents: 1_000, grant: create(:grant))
      create(:allocation, source: award, allocatable: reg, amount: 1_000)
    end

    it "counts distinct recipients who attended — once across trainings, recipients only" do
      # 3 attended seats (recipient ×2 + the no-scholarship attendee), but 1 recipient person.
      expect(report.attended_count).to eq(3)
      expect(report.recipient_count).to eq(1)
    end

    it "splits by delivery format (a cross-format person counts in each)" do
      expect(report.recipient_count(on_demand: false)).to eq(1)
      expect(report.recipient_count(on_demand: true)).to eq(1)
    end

    it "counts recipients with the chosen attendance outcome" do
      expect(report.recipient_count("registered")).to eq(1)
      expect(report.recipient_count(EventRegistration::FILTER_ALL)).to eq(2)
    end
  end

  describe "grouping, totals, and featured year" do
    let(:e2024) { create(:event, facilitator_training: true, start_date: Date.new(2024, 5, 1)) }
    let(:e2025a) { create(:event, facilitator_training: true, cost_cents: 50_000, start_date: Date.new(2025, 3, 1)) }
    let(:e2025b) { create(:event, facilitator_training: true, start_date: Date.new(2025, 11, 1)) }

    subject(:report) { report_for([ e2025b, e2024, e2025a ], featured_year: 2025) }

    before do
      person = create(:person)
      reg = create(:event_registration, event: e2025a, registrant: person, status: "attended")
      award = create(:scholarship, recipient: person, amount_cents: 5_000, grant: create(:grant))
      create(:allocation, source: award, allocatable: reg, amount: 5_000)
    end

    it "groups by calendar year, newest first" do
      expect(report.years.map(&:year)).to eq([ 2025, 2024 ])
    end

    it "orders each year's columns by start date" do
      expect(report.years.first.columns.map(&:event)).to eq([ e2025a, e2025b ])
    end

    it "sums scholarship dollars across a year's columns" do
      expect(report.years.first.scholarship_cents).to eq(5_000)
    end

    it "leads with the requested featured year" do
      expect(report.featured_year.year).to eq(2025)
      expect(report.prior_year.year).to eq(2024)
    end

    it "leads with an all-trainings aggregate when no year is featured (all-time)" do
      all_time = report_for([ e2025b, e2024, e2025a ])
      expect(all_time.featured_year.year).to be_nil
      expect(all_time.featured_year.scholarship_cents).to eq(5_000)
      expect(all_time.prior_year).to be_nil
    end

    it "resolves an all-time period to the whole report" do
      period = report.period_scope("all_time")
      expect(period.metrics.scholarship_cents).to eq(5_000)
    end
  end

  describe "#any?" do
    it "is false with no events" do
      expect(described_class.new([]).any?).to be(false)
    end

    it "is true with at least one event" do
      expect(report_for([ create(:event, facilitator_training: true) ]).any?).to be(true)
    end
  end
end
