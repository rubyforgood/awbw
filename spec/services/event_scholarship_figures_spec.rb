require "rails_helper"

RSpec.describe EventScholarshipFigures do
  let(:event) { create(:event, cost_cents: 10_000) }
  let(:person1) { create(:person) }
  let(:person2) { create(:person) }
  let(:person3) { create(:person) }

  let!(:reg1) { create(:event_registration, event: event, registrant: person1, status: "attended") }
  let!(:reg2) { create(:event_registration, event: event, registrant: person2, status: "attended") }

  before do
    funded = create(:scholarship, recipient: person1, amount_cents: 4_000, grant: create(:grant))
    create(:allocation, source: funded, allocatable: reg1, amount: 4_000)

    unfunded = create(:scholarship, recipient: person2, amount_cents: 2_000, grant: nil)
    create(:allocation, source: unfunded, allocatable: reg2, amount: 2_000)

    # A scholarship on a cancelled registration must be ignored (inactive).
    cancelled = create(:event_registration, event: event, registrant: person3, status: "cancelled")
    ignored = create(:scholarship, recipient: person3, amount_cents: 9_000, grant: create(:grant))
    create(:allocation, source: ignored, allocatable: cancelled, amount: 9_000)
  end

  subject(:figures) { described_class.new([ event ]).for(event) }

  it "splits scholarship dollars and counts into funded vs unfunded" do
    expect(figures.funded_cents).to eq(4_000)
    expect(figures.unfunded_cents).to eq(2_000)
    expect(figures.funded_count).to eq(1)
    expect(figures.unfunded_count).to eq(1)
    expect(figures.scholarship_cents).to eq(6_000)
    expect(figures.scholarship_count).to eq(2)
  end

  it "counts attended registrations (cancelled excluded)" do
    expect(figures.attended_count).to eq(2)
  end

  # An incomplete attendance keeps its scholarship — the money stayed with the
  # event — but doesn't count as someone who completed the training. The two are
  # reported side by side rather than one folded into the other.
  it "counts an incomplete attendance separately, keeping its scholarship money" do
    partial = create(:person)
    reg = create(:event_registration, event: event, registrant: partial, status: "incomplete_attendance")
    award = create(:scholarship, recipient: partial, amount_cents: 3_000, grant: nil)
    create(:allocation, source: award, allocatable: reg, amount: 3_000)

    expect(figures.attended_count).to eq(2)
    expect(figures.incomplete_count).to eq(1)
    expect(figures.unfunded_cents).to eq(5_000)
    expect(figures.scholarship_count).to eq(3)
  end

  it "counts a partial attendance that transferred out as incomplete, matching the dashboard" do
    create(:event_registration, event: event, status: "incomplete_attendance").update!(status: "transferred_out")

    expect(figures.attended_count).to eq(2)
    expect(figures.incomplete_count).to eq(1)
    expect(figures.incomplete_count).to eq(EventDashboard.new(event).attendance_count_for("incomplete_attendance"))
  end

  it "counts an AWBW self-donated grant as unfunded, matching the dashboard" do
    awbw = create(:organization, name: "A Window Between Worlds")
    reg = create(:event_registration, event: event, registrant: create(:person), status: "attended")
    subsidy = create(:scholarship, recipient: reg.registrant, amount_cents: 1_000, grant: create(:grant, funder: awbw))
    create(:allocation, source: subsidy, allocatable: reg, amount: 1_000)

    figures = described_class.new([ event ]).for(event)
    expect(figures.funded_cents).to eq(4_000)
    expect(figures.unfunded_cents).to eq(3_000)
    expect(figures.unfunded_count).to eq(2)
  end

  describe "funder narrowing" do
    it "counts only scholarships drawn from the given funder's grants" do
      funder = create(:organization, name: "Community Trust")
      reg = create(:event_registration, event: event, registrant: create(:person), status: "attended")
      award = create(:scholarship, recipient: reg.registrant, amount_cents: 5_000, grant: create(:grant, funder: funder))
      create(:allocation, source: award, allocatable: reg, amount: 5_000)

      figures = described_class.new([ event ], funder: funder).for(event)
      expect(figures.funded_cents).to eq(5_000)
      expect(figures.unfunded_cents).to eq(0)
      expect(figures.scholarship_count).to eq(1)
    end

    it "counts nothing for a funder who gave no grants" do
      funder = create(:organization, name: "Empty Fund")
      figures = described_class.new([ event ], funder: funder).for(event)
      expect(figures.scholarship_cents).to eq(0)
      expect(figures.scholarship_count).to eq(0)
    end
  end

  # The report and a single event's dashboard must never disagree.
  it "matches the event's dashboard" do
    dashboard = EventDashboard.new(event)

    expect(figures.funded_cents).to eq(dashboard.funded_scholarship_cents)
    expect(figures.unfunded_cents).to eq(dashboard.unfunded_scholarship_cents)
    expect(figures.funded_count).to eq(dashboard.funded_scholarship_count)
    expect(figures.unfunded_count).to eq(dashboard.unfunded_scholarship_count)
    expect(figures.attended_count).to eq(dashboard.attendance_count_for("attended"))
    expect(figures.incomplete_count).to eq(dashboard.attendance_count_for("incomplete_attendance"))
  end

  it "counts an award left on a transferred-out registration at the event transferred into" do
    person = create(:person)
    transferred = create(:event_registration, event: event, registrant: person, status: "transferred_out")
    create(:event_registration, registrant: person, status: "registered", transferred_from_registration: transferred)
    award = create(:scholarship, recipient: person, amount_cents: 1_000, grant: create(:grant))
    create(:allocation, source: award, allocatable: transferred, amount: 1_000)

    expect(figures.funded_cents).to eq(4_000)
    expect(figures.funded_recipients).not_to include(person)
    expect(figures.funded_cents).to eq(EventDashboard.new(event).funded_scholarship_cents)
    expect(figures.funded_count).to eq(EventDashboard.new(event).funded_scholarship_count)
  end

  it "returns zeros for an event with no registrations" do
    other = create(:event, cost_cents: 10_000)
    expect(described_class.new([ event, other ]).for(other)).to eq(described_class::EMPTY)
  end

  it "loads every event in a fixed number of queries" do
    events = [ event ] + Array.new(3) do
      other = create(:event)
      reg = create(:event_registration, event: other, registrant: create(:person), status: "attended")
      award = create(:scholarship, recipient: reg.registrant, amount_cents: 1_000, grant: create(:grant))
      create(:allocation, source: award, allocatable: reg, amount: 1_000)
      other
    end

    # The Setting row is read once per request and memoized on Current, so warm it
    # here rather than letting the count depend on whether setup happened to read it.
    Setting.current

    queries = 0
    counter = ->(_name, _start, _finish, _id, payload) { queries += 1 unless payload[:name].to_s.match?(/SCHEMA|TRANSACTION/) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      loader = described_class.new(events)
      events.each { |e| loader.for(e) }
    end

    # 4 batch component queries (registrations, scholarship rows, status counts,
    # pre-transfer outcomes) + 1 transfer lookup (ScholarshipDollarRegistrations)
    # + 1 recipient lookup shared by every event and both funded/unfunded splits + 2
    # constant queries classifying AWBW-donated grants as subsidy (the org lookup +
    # its grant ids). All independent of event count — that's the point, since this
    # replaced one EventDashboard per event.
    expect(queries).to eq(8)
  end

  # The report rows expand to name the people behind each split, so the loader has
  # to carry recipients too — batched, rather than reviving a dashboard per event.
  describe "per-recipient splits" do
    it "names the recipients and their dollars on each side" do
      expect(figures.funded_recipients).to eq([ person1 ])
      expect(figures.unfunded_recipients).to eq([ person2 ])
      expect(figures.funded_cents_by_recipient).to eq(person1.id => 4_000)
      expect(figures.unfunded_cents_by_recipient).to eq(person2.id => 2_000)
    end

    it "matches the event's dashboard" do
      dashboard = EventDashboard.new(event)

      expect(figures.funded_recipients).to eq(dashboard.funded_scholarship_recipients)
      expect(figures.unfunded_recipients).to eq(dashboard.unfunded_scholarship_recipients)
      expect(figures.funded_cents_by_recipient).to eq(dashboard.funded_scholarship_cents_by_recipient)
      expect(figures.unfunded_cents_by_recipient).to eq(dashboard.unfunded_scholarship_cents_by_recipient)
    end

    it "returns empty splits for an event with no scholarships" do
      other = create(:event, cost_cents: 10_000)
      empty = described_class.new([ event, other ]).for(other)

      expect(empty.funded_recipients).to be_empty
      expect(empty.unfunded_cents_by_recipient).to be_empty
    end
  end

  describe "a transfer to an earlier training" do
    let(:march) { create(:event, start_date: Time.zone.local(2027, 3, 18, 9), end_date: Time.zone.local(2027, 3, 19, 17), cost_cents: 50_000) }
    let(:november) { create(:event, start_date: Time.zone.local(2026, 11, 5, 9), end_date: Time.zone.local(2026, 11, 6, 17)) }
    let(:recipient) { create(:person) }
    let(:origin) { create(:event_registration, event: march, registrant: recipient, status: "transferred_out") }

    before do
      create(:event_registration, event: november, registrant: recipient, status: "attended", transferred_from_registration: origin)
      create(:allocation, source: create(:scholarship, recipient: recipient, amount_cents: 50_000, grant: nil), allocatable: origin, amount: 50_000)
    end

    it "counts the award once, at the earlier training, matching each dashboard" do
      figures = described_class.new([ march, november ])

      expect(figures.for(november).unfunded_cents).to eq(50_000)
      expect(figures.for(november).unfunded_cents_by_recipient).to eq(recipient.id => 50_000)
      expect(figures.for(march).unfunded_cents).to eq(0)
      expect(figures.for(november).scholarship_cents).to eq(EventDashboard.new(november).scholarship_total_cents)
    end
  end
end
