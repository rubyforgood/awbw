require "rails_helper"

RSpec.describe FacilitatorCountsReconciliation do
  subject(:reconciliation) { described_class.new }

  def metric(key) = described_class::METRICS.find { |candidate| candidate.key == key }

  def line(key, year) = reconciliation.lines(metric(key)).find { |candidate| candidate.year == year }

  before do
    FmPersonnel.create!(fm_id: "PS1", data: { "PersonID" => "001", "ProjectID" => "P1", "DateEntered" => "03/15/2019" })
    FmPersonnel.create!(fm_id: "PS2", data: { "PersonID" => "001", "ProjectID" => "P2", "DateEntered" => "2019-07-01" })
    FmPersonnel.create!(fm_id: "PS3", data: { "PersonID" => "002", "ProjectID" => "P2", "DateEntered" => "" })
  end

  it "compares FAs started with FileMaker Personnel rows entered that year" do
    create(:affiliation, type: "facilitator", start_date: Date.new(2019, 4, 1))
    create(:affiliation, type: "facilitator", start_date: Date.new(2019, 5, 1))

    expect(line(:started, 2019)).to have_attributes(portal: 2, filemaker: 1, difference: 1,
                                                     filters: { kind: "facilitator", start_year: 2019 })
    expect(line(:programs_started, 2019)).to have_attributes(portal: 2, filemaker: 2)
  end

  it "sets active FAs beside who logged a FileMaker workshop that year" do
    FmWorkshopLog.create!(fm_id: "R1", data: { "WorkshopDate" => "02/06/2020", "LeaderID" => "001", "ProjectID" => "P1" })
    FmWorkshopLog.create!(fm_id: "R2", data: { "WorkshopDate" => "05/06/2020", "LeaderID" => "001", "ProjectID" => "P2" })
    FmWorkshopLog.create!(fm_id: "R3", data: { "WorkshopDate" => "05/06/2020", "LeaderID" => "", "ProjectID" => "P3" })

    expect(line(:facilitators, 2020)).to have_attributes(filemaker: 1, filters: { kind: "facilitator", active_year: 2020 })
    expect(line(:programs, 2020).filemaker).to eq(3)
  end

  it "compares training attendance, counting only FileMaker training events" do
    FmEvent.create!(fm_id: "E1", data: { "Title" => "Facilitator Training", "Category" => "Training", "EventDate" => "04/12/2019" })
    FmEvent.create!(fm_id: "E2", data: { "Title" => "Gala", "EventDate" => "04/12/2019" })
    FmEvent.create!(fm_id: "E3", data: { "Title" => "TAC193", "EventDate" => "2019-10-17 00:00:00" })
    FmEvent.create!(fm_id: "E4", data: { "Title" => "TAC193 Interest", "Category" => "Training", "EventDate" => "2019-10-17 00:00:00" })
    FmParticipant.create!(fm_id: "PR1", data: { "EventID" => "E1", "ParticipantID" => "001", "Attended" => "1" })
    FmParticipant.create!(fm_id: "PR2", data: { "EventID" => "E1", "ParticipantID" => "002", "Attended" => "" })
    FmParticipant.create!(fm_id: "PR3", data: { "EventID" => "E2", "ParticipantID" => "003", "Attended" => "1" })
    FmParticipant.create!(fm_id: "PR4", data: { "EventID" => "E3", "ParticipantID" => "004", "Attended" => "1" })
    FmParticipant.create!(fm_id: "PR5", data: { "EventID" => "E4", "ParticipantID" => "005", "Attended" => "1" })
    training = create(:event, facilitator_training: true, start_date: Time.zone.local(2019, 6, 1, 9))
    create(:event_registration, event: training, status: "attended")
    create(:event_registration, event: training, status: "no_show")

    expect(line(:trained, 2019)).to have_attributes(portal: 1, filemaker: 2, filters: { kind: "facilitator", trained_year: 2019 })
  end

  it "counts a FileMaker participant whose Status says attended" do
    FmEvent.create!(fm_id: "E1", data: { "Title" => "TAC243", "EventDate" => "2024-11-07 00:00:00" })
    FmParticipant.create!(fm_id: "PR1", data: { "EventID" => "E1", "ParticipantID" => "001", "Attended" => "", "Status" => "Registered Attended" })
    FmParticipant.create!(fm_id: "PR2", data: { "EventID" => "E1", "ParticipantID" => "002", "Attended" => "", "Status" => "Registered" })

    expect(line(:trained, 2024).filemaker).to eq(1)
  end

  it "leaves FileMaker's trained count blank for a year whose trainings recorded no attendance" do
    FmEvent.create!(fm_id: "E1", data: { "Title" => "TAC221", "EventDate" => "2022-03-24 00:00:00" })
    FmParticipant.create!(fm_id: "PR1", data: { "EventID" => "E1", "ParticipantID" => "001", "Attended" => "", "Status" => "" })

    expect(line(:trained, 2022)).to have_attributes(filemaker: nil, difference: nil)
  end

  it "covers every year from FileMaker's first through this one" do
    expect(reconciliation.years).to eq((2019..Date.current.year).to_a.reverse)
  end
end
