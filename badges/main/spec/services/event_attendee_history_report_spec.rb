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
  let(:past_facilitator) { create(:person) }
  let(:past_trainee) { create(:person) }
  let(:past_social) { create(:person) }

  before do
    facilitator(first_timer, training.start_date)
    facilitator(past_facilitator, Date.new(2015, 1, 1), Date.new(2017, 1, 1))
    register(past_trainee, event_on("Old Training", Date.new(2024, 4, 1)))
    register(past_social, event_on("Community Social", Date.new(2023, 6, 1), facilitator_training: false))
    [ first_timer, past_facilitator, past_trainee, past_social ].each { |person| register(person, training) }
  end

  def status_of(person, in_report: report)
    in_report.columns.first.statuses[person.id].status
  end

  it "reads each person's attendance before the event's start date" do
    expect(status_of(first_timer)).to eq(:first_timer)
    expect(status_of(past_facilitator)).to eq(:returning_trainee)
    expect(status_of(past_trainee)).to eq(:returning_trainee)
    expect(status_of(past_social)).to eq(:returning_other_events)
  end

  it "splits by any earlier event, and by an earlier training" do
    expect([ report.first_timer_count, report.returnee_count ]).to eq([ 1, 3 ])
    expect([ report.new_trainee_count, report.returning_trainee_count ]).to eq([ 2, 2 ])
  end

  it "counts only earlier events the person attended, whatever the attendance filter" do
    no_show_before = create(:person)
    register(no_show_before, event_on("Missed Training", Date.new(2025, 1, 1)), status: "no_show")
    register(no_show_before, training)
    everyone = described_class.new([ training.decorate ], attendance_status: EventRegistration::FILTER_ALL)

    expect(status_of(no_show_before)).to eq(:first_timer)
    expect(status_of(no_show_before, in_report: everyone)).to eq(:first_timer)
  end

  it "counts the people at each event by the attendance filter" do
    register(create(:person), training, status: "no_show")
    no_shows = described_class.new([ training.decorate ], attendance_status: "no_show")
    everyone = described_class.new([ training.decorate ], attendance_status: EventRegistration::FILTER_ALL)

    expect([ report.person_count, no_shows.person_count, everyone.person_count ]).to eq([ 4, 1, 5 ])
  end

  it "classifies people at non-training events too" do
    social = event_on("Open Studio", Date.new(2026, 6, 1), facilitator_training: false)
    register(past_social, social)
    studio = described_class.new([ social.decorate ])

    expect(status_of(past_social, in_report: studio)).to eq(:returning_trainee)
  end

  it "counts a person once for the period in the distinct figure" do
    fall = event_on("Fall Training", Date.new(2026, 9, 1))
    register(first_timer, fall)
    both = described_class.new([ training, fall ].map(&:decorate))

    expect(both.person_count).to eq(5)
    expect(both.distinct_person_count).to eq(4)
  end

  it "charts first-timers and returnees" do
    expect(report.chart_series.map { |series| series[:name] }).to eq(%w[ First-timer Returnee ])
  end
end
