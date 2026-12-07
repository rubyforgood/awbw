require "rails_helper"

RSpec.describe EventAttendeeHistoryReport do
  def event_on(title, start_date, facilitator_training: true)
    create(:event, title: title, abbreviation: title.parameterize.upcase.first(6),
                   facilitator_training: facilitator_training, start_date: start_date, end_date: start_date)
  end

  def register(person, event, status: "attended")
    create(:event_registration, event: event, registrant: person, status: status)
  end

  def facilitator(person, start_date, end_date = nil)
    create(:affiliation, person: person, organization: create(:organization),
                         type: "facilitator", start_date: start_date, end_date: end_date)
  end

  let(:training) { event_on("Spring Training", Date.new(2026, 3, 1)) }
  let(:report) { described_class.new([ training.decorate ]) }

  let(:first_timer) { create(:person) }
  let(:active) { create(:person) }
  let(:lapsed) { create(:person) }
  let(:other_events) { create(:person) }

  before do
    facilitator(first_timer, training.start_date)
    facilitator(active, Date.new(2019, 5, 1))
    facilitator(lapsed, Date.new(2015, 1, 1), Date.new(2017, 1, 1))
    register(other_events, event_on("Community Social", Date.new(2023, 6, 1), facilitator_training: false))
    [ first_timer, active, lapsed, other_events ].each { |person| register(person, training) }
  end

  it "splits the people at a training into first-timers and returnees by their history before its start date" do
    statuses = report.columns.first.statuses.transform_values(&:status)

    expect(statuses).to eq(
      first_timer.id => :first_timer, active.id => :returnee, lapsed.id => :returnee, other_events.id => :returnee
    )
    expect([ report.first_timer_count, report.returnee_count ]).to eq([ 1, 3 ])
  end

  it "counts an earlier registration only when it matches the attendance filter" do
    no_show_before = create(:person)
    register(no_show_before, event_on("Old Training", Date.new(2024, 1, 1)), status: "no_show")
    register(no_show_before, training)

    expect(report.columns.first.statuses[no_show_before.id].status).to eq(:first_timer)

    everything = described_class.new([ training.decorate ], attendance_status: EventRegistration::FILTER_ALL)
    expect(everything.columns.first.statuses[no_show_before.id].status).to eq(:returnee)
  end

  it "reads history from every year, not just the events in the report" do
    later = event_on("Fall Training", Date.new(2026, 9, 1))
    register(first_timer, later)
    fall_only = described_class.new([ later.decorate ])

    expect(fall_only.columns.first.statuses[first_timer.id].status).to eq(:returnee)
  end

  it "leaves people whose only registrations aren't attended out by default" do
    register(create(:person), training, status: "no_show")

    expect(report.person_count).to eq(4)
  end

  it "counts the people on registrations matching the attendance filter" do
    register(create(:person), training, status: "no_show")
    register(create(:person), training, status: "registered")

    everyone = described_class.new([ training.decorate ], attendance_status: EventRegistration::FILTER_ALL)
    no_shows = described_class.new([ training.decorate ], attendance_status: "no_show")

    expect([ report.person_count, everyone.person_count, no_shows.person_count ]).to eq([ 4, 6, 1 ])
  end

  it "counts a person once for the period in the distinct figure" do
    fall = event_on("Fall Training", Date.new(2026, 9, 1))
    register(first_timer, fall)
    both = described_class.new([ training, fall ].map(&:decorate))

    expect(both.person_count).to eq(5)
    expect(both.distinct_person_count).to eq(4)
    expect(both.years.first.distinct_person_count).to eq(4)
  end
end
