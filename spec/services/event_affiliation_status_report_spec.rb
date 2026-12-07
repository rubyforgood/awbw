require "rails_helper"

RSpec.describe EventAffiliationStatusReport do
  let(:training) do
    create(:event, title: "Spring Training", abbreviation: "SPR26", facilitator_training: true,
                   start_date: Date.new(2026, 3, 1), end_date: Date.new(2026, 3, 1))
  end
  let(:report) { described_class.new([ training.decorate ]) }

  def attend(person, status: "attended")
    create(:event_registration, event: training, registrant: person, status: status)
  end

  def facilitator(person, start_date, end_date = nil)
    create(:affiliation, person: person, organization: create(:organization),
                         type: "facilitator", start_date: start_date, end_date: end_date)
  end

  let(:first_timer) { create(:person) }
  let(:refresher) { create(:person) }
  let(:returnee) { create(:person) }

  before do
    facilitator(first_timer, training.start_date)
    facilitator(refresher, Date.new(2019, 5, 1))
    facilitator(returnee, Date.new(2015, 1, 1), Date.new(2017, 1, 1))
    [ first_timer, refresher, returnee ].each { |person| attend(person) }
  end

  it "splits the people at a training by their own facilitator history on its start date" do
    column = report.columns.first

    expect(column.statuses.transform_values(&:status)).to eq(
      first_timer.id => :new, refresher.id => :ongoing, returnee.id => :reinstated
    )
  end

  it "counts only attended registrations by default" do
    attend(create(:person), status: "no_show")

    expect(report.person_count).to eq(3)
  end

  it "counts a person once for the period in the distinct figure" do
    fall = create(:event, title: "Fall Training", abbreviation: "FAL26", facilitator_training: true,
                          start_date: Date.new(2026, 9, 1), end_date: Date.new(2026, 9, 1))
    create(:event_registration, event: fall, registrant: first_timer, status: "attended")
    both = described_class.new([ training, fall ].map(&:decorate))

    expect(both.person_count).to eq(4)
    expect(both.distinct_person_count).to eq(3)
    expect(both.years.first.distinct_person_count).to eq(3)
  end

  it "labels the chart series for people" do
    expect(report.chart_series.map { |series| series[:name] }).to eq(%w[ First-timer Refresher Returnee ])
  end
end
