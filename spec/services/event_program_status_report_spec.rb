require "rails_helper"

RSpec.describe EventProgramStatusReport do
  def training(title, start_date)
    create(:event, title: title, abbreviation: title.parameterize.upcase.first(6),
                   facilitator_training: true, start_date: start_date, end_date: start_date)
  end

  def represent(organization, event, status: "attended")
    registration = create(:event_registration, event: event, registrant: create(:person), status: status)
    registration.event_registration_organizations.create!(organization: organization)
    registration
  end

  def facilitator_since(organization, start_date, end_date = nil)
    create(:affiliation, organization: organization, person: create(:person),
                         type: "facilitator", start_date: start_date, end_date: end_date)
  end

  let(:spring) { training("Spring Training", Date.new(2026, 3, 1)) }
  let(:fall) { training("Fall Training", Date.new(2026, 9, 1)) }
  let(:report) { described_class.new([ spring, fall ].map(&:decorate)) }

  describe "per training" do
    let(:brand_new) { create(:organization, name: "Brand New") }
    let(:established) { create(:organization, name: "Established") }
    let(:lapsed) { create(:organization, name: "Lapsed") }

    before do
      # Its first facilitator affiliation is minted by the training itself.
      facilitator_since(brand_new, spring.start_date)
      facilitator_since(established, Date.new(2019, 5, 1))
      facilitator_since(lapsed, Date.new(2015, 1, 1), Date.new(2017, 1, 1))

      [ brand_new, established, lapsed ].each { |organization| represent(organization, spring) }
    end

    it "splits the organizations represented at each training by status on its start date" do
      column = report.years.first.columns.first

      expect(column.event).to eq(spring)
      expect(column.new_count).to eq(1)
      expect(column.ongoing_count).to eq(1)
      expect(column.reinstated_count).to eq(1)
      expect(column.organization_count).to eq(3)
    end

    it "counts a same-day (start == end) facilitation dated to the training as New" do
      # The minted affiliation with a same-day span is still the training's own,
      # not prior history (ADR-0001 D8) — so it must not read Ongoing.
      one_day = create(:organization, name: "One Day")
      facilitator_since(one_day, spring.start_date, spring.start_date)
      represent(one_day, spring)

      column = report.years.first.columns.first

      expect(column.statuses[one_day.id].status).to eq(:new)
      expect(column.new_count).to eq(2)
    end

    it "reads Ongoing for an org with a prior active facilitator plus one minted at the training" do
      # Status is judged over ALL the org's facilitator affiliations (ADR-0001 D5),
      # so the training-minted one does not downgrade an already-running program.
      mixed = create(:organization, name: "Mixed")
      facilitator_since(mixed, Date.new(2019, 5, 1))  # prior, still active
      facilitator_since(mixed, spring.start_date)     # minted at this training
      represent(mixed, spring)

      column = report.years.first.columns.first

      expect(column.statuses[mixed.id].status).to eq(:ongoing)
      expect(column.ongoing_count).to eq(2)
    end

    it "counts only organizations on attended registrations by default" do
      (EventRegistration::ATTENDANCE_STATUSES - [ "attended" ]).each do |status|
        represent(create(:organization, name: "Not attended #{status}"), spring, status: status)
      end

      column = report.years.first.columns.first
      expect(column.organization_count).to eq(3)
      expect(column.statuses.keys).to match_array([ brand_new.id, established.id, lapsed.id ])
    end

    it "counts the organizations on registrations with the chosen attendance outcome" do
      registered = create(:organization, name: "Registered only")
      represent(registered, spring, status: "registered")

      column = described_class.new([ spring.decorate ], attendance_status: "registered").columns.first

      expect(column.statuses.keys).to eq([ registered.id ])
    end

    it "counts every registration's organizations for all outcomes" do
      no_show = create(:organization, name: "No show")
      represent(no_show, spring, status: "no_show")

      column = described_class.new([ spring.decorate ], attendance_status: EventRegistration::FILTER_ALL).columns.first

      expect(column.organization_count).to eq(4)
    end

    it "reads each organization as of the training it attended, not as of today" do
      # By the fall training the brand-new org has been facilitating since spring.
      represent(brand_new, fall)

      fall_column = report.columns.find { |column| column.event == fall }

      expect(fall_column.ongoing_count).to eq(1)
      expect(fall_column.new_count).to eq(0)
    end
  end

  describe "adding them up" do
    let(:repeat_org) { create(:organization, name: "Repeat") }
    let(:one_off) { create(:organization, name: "One Off") }

    before do
      facilitator_since(repeat_org, spring.start_date)
      facilitator_since(one_off, Date.new(2019, 5, 1))
      represent(repeat_org, spring)
      represent(repeat_org, fall)
      represent(one_off, fall)
    end

    it "sums the rows as organization-trainings, counting a repeat attender twice" do
      expect(report.organization_count).to eq(3)
      expect(report.new_count).to eq(1)     # Repeat, at spring
      expect(report.ongoing_count).to eq(2) # Repeat at fall, One Off at fall
    end

    it "counts each organization once for the period, at its earliest training" do
      expect(report.distinct_organization_count).to eq(2)
      expect(report.distinct_new_count).to eq(1)     # Repeat, as it was in spring
      expect(report.distinct_ongoing_count).to eq(1) # One Off
      expect(report).to be_repeat_organizations
    end
  end

  describe "grouping" do
    let(:last_year) { training("Prior Training", Date.new(2025, 6, 1)) }
    let(:report) { described_class.new([ spring, fall, last_year ].map(&:decorate)) }

    before do
      organization = create(:organization)
      facilitator_since(organization, Date.new(2019, 5, 1))
      [ spring, fall, last_year ].each { |event| represent(organization, event) }
    end

    it "groups columns by calendar year, newest first, chronological within a year" do
      expect(report.years.map(&:year)).to eq([ 2026, 2025 ])
      expect(report.years.first.columns.map(&:event)).to eq([ spring, fall ])
    end

    it "totals each year separately" do
      expect(report.years.first.organization_count).to eq(2)
      expect(report.years.last.organization_count).to eq(1)
    end

    it "counts the repeat organization once per year in the distinct view" do
      expect(report.years.first.distinct_organization_count).to eq(1)
      expect(report.distinct_organization_count).to eq(1)
    end
  end

  it "is empty without trainings" do
    empty = described_class.new([])

    expect(empty).not_to be_any
    expect(empty.organization_count).to eq(0)
    expect([ empty.distinct_new_count, empty.distinct_ongoing_count, empty.distinct_reinstated_count ]).to eq([ 0, 0, 0 ])
  end

  it "loads the organizations and their affiliations in a fixed number of queries" do
    6.times do |index|
      organization = create(:organization, name: "Org #{index}")
      facilitator_since(organization, Date.new(2019, 5, 1))
      represent(organization, spring)
    end

    subject_report = report # build the events before measuring

    queries = 0
    counter = ->(*, payload) { queries += 1 unless payload[:name].to_s.match?(/SCHEMA|TRANSACTION/) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { subject_report.columns }

    expect(queries).to be <= 3
  end
end
