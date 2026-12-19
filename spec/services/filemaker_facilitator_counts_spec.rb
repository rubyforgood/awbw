require "rails_helper"

RSpec.describe FilemakerFacilitatorCounts do
  subject(:counts) { described_class.new }

  def personnel(fm_id, person, project, entered, status: "Active", notes: "")
    FmPersonnel.create!(fm_id: fm_id, data: { "PersonID" => person, "ProjectID" => project, "DateEntered" => entered,
                                              "Status" => status, "Notes" => notes })
  end

  it "counts people and projects with a Personnel row running that year" do
    personnel("PS1", "001", "P1", "2019-03-15 00:00:00")
    personnel("PS2", "002", "P1", "2020-07-01 00:00:00")
    personnel("PS3", "001", "P2", "2020-07-01 00:00:00")

    expect(counts.row(2019)).to have_attributes(facilitators: 1, programs: 1)
    expect(counts.row(2020)).to have_attributes(facilitators: 2, programs: 2)
  end

  it "ends an Inactive row where the import's end evidence places it" do
    personnel("PS1", "001", "P1", "2019-03-15 00:00:00", status: "Inactive", notes: "6/1/2020 no longer at agency")

    expect(counts.row(2020).facilitators).to eq(1)
    expect(counts.row(2021).facilitators).to eq(0)
  end

  it "labels each project that added a facilitator New, Ongoing or Reinstated" do
    personnel("PS1", "001", "P1", "2018-03-15 00:00:00")
    personnel("PS2", "002", "P1", "2020-03-15 00:00:00")
    personnel("PS3", "003", "P2", "2015-03-15 00:00:00", status: "Inactive", notes: "6/1/2016 no longer at agency")
    personnel("PS4", "004", "P2", "2020-05-01 00:00:00")
    personnel("PS5", "005", "P3", "2020-09-01 00:00:00")

    expect(counts.row(2020).program_types).to eq(new: 1, ongoing: 1, reinstated: 1)
  end

  it "skips rows with no readable entry date and has no row before FileMaker's first" do
    personnel("PS1", "001", "P1", "9999-99-99 99:99:99")
    personnel("PS2", "002", "P1", "2021-03-15 00:00:00")

    expect(counts.row(2021).facilitators).to eq(1)
    expect(counts.row(2020)).to be_nil
  end
end
