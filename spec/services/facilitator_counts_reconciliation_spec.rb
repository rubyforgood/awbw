require "rails_helper"

RSpec.describe FacilitatorCountsReconciliation do
  subject(:reconciliation) { described_class.new }

  let(:facilitators) { described_class::METRICS.find { |metric| metric.key == :facilitators } }

  it "lines up the portal count with the spreadsheet figure for each reported year" do
    create(:affiliation, type: "facilitator", start_date: Date.new(2019, 1, 1))

    line = reconciliation.lines(facilitators).find { |candidate| candidate.year == 2020 }
    expect(line).to have_attributes(portal: 1, reported: 469, difference: -468)
    expect(line.link_params).to eq(kind: "facilitator", active_year: 2020)
  end

  it "counts distinct FileMaker workshop loggers per year" do
    FmWorkshopLog.create!(fm_id: "R1", data: { "Year__c" => "2019", "LeaderID" => "001", "ProjectID" => "P1" })
    FmWorkshopLog.create!(fm_id: "R2", data: { "Year__c" => "2019", "LeaderID" => "001", "ProjectID" => "P2" })
    FmWorkshopLog.create!(fm_id: "R3", data: { "Year__c" => "2019", "LeaderID" => "", "ProjectID" => "P2" })

    line = reconciliation.lines(facilitators).find { |candidate| candidate.year == 2019 }
    programs = reconciliation.lines(described_class::METRICS.find { |metric| metric.key == :programs })
      .find { |candidate| candidate.year == 2019 }
    expect(line.filemaker).to eq(1)
    expect(programs.filemaker).to eq(2)
  end

  it "counts attendees of FileMaker training events by year" do
    FmEvent.create!(fm_id: "E1", data: { "Title" => "Facilitator Training", "Year" => "2019" })
    FmEvent.create!(fm_id: "E2", data: { "Title" => "Gala", "Year" => "2019" })
    FmParticipant.create!(fm_id: "PR1", data: { "EventID" => "E1", "Attended" => "1" })
    FmParticipant.create!(fm_id: "PR2", data: { "EventID" => "E1", "Attended" => "" })
    FmParticipant.create!(fm_id: "PR3", data: { "EventID" => "E2", "Attended" => "1" })

    expect(reconciliation.filemaker_trainings).to eq(2019 => 1)
  end

  it "shows attended registrations for trainings run as portal events" do
    event = create(:event, abbreviation: "TAC263")
    create(:event_registration, event: event, status: "attended")
    create(:event_registration, event: event, status: "no_show")

    training = reconciliation.trainings.find { |candidate| candidate.code == "TAC263" }
    expect(training).to have_attributes(event: event, attended: 1, reported: 54)
    expect(reconciliation.trainings.find { |candidate| candidate.code == "TAC211" }.event).to be_nil
  end
end
