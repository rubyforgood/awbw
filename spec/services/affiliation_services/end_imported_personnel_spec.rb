require "rails_helper"

RSpec.describe AffiliationServices::EndImportedPersonnel do
  let!(:person) { create(:person, filemaker_code: "00006") }
  let!(:program) { create(:organization, filemaker_code: "ORG00001, P0001") }
  let!(:import_user) { create(:user) }

  before do
    Setting.create!(import_user:)
    FmProject.create!(fm_id: "P0001", data: { "OrgID" => "ORG00001" })
  end

  def personnel(fm_id, **data)
    FmPersonnel.create!(fm_id:, data: { "PersonID" => "00006", "ProjectID" => "P0001", "Role" => "Leader",
                                        "Status" => "Active", "DateEntered" => "2015-03-01 00:00:00" }.merge(data.stringify_keys))
  end

  def close_project(on)
    FmProject.find_by!(fm_id: "P0001").update!(data: { "OrgID" => "ORG00001", "CloseDate" => on })
  end

  def end_imported
    AffiliationServices::ImportPersonnel.new(run: "test").call
    described_class.new.call
  end

  it "ends an Inactive row on its project's close date and says so" do
    close_project("2022-06-30 00:00:00")
    personnel("PS0001", Status: "Inactive")

    result = end_imported

    affiliation = person.affiliations.sole
    expect(affiliation).to have_attributes(end_date: Date.new(2022, 6, 30), inactive: true)
    expect(affiliation.comments.pluck(:body)).to include("Ends 2022-06-30, from the project's close date.")
    expect(result.sources).to eq(project_closed: 1)
  end

  it "folds a row its end date makes identical to another into that one, keeping both codes" do
    twin = create(:affiliation, :facilitator, person:, organization: program, filemaker_code: "PS0001",
                                              start_date: Date.new(2015, 3, 1), end_date: Date.new(2015, 12, 31), inactive: true)
    personnel("PS0002", Status: "Inactive")

    result = end_imported

    expect(result.results[:folded].size).to eq(1)
    expect(person.affiliations.sole).to eq(twin)
    expect(twin.reload.filemaker_code).to eq("PS0001, PS0002")
    expect(twin.comments.pluck(:body)).to include(
      a_string_starting_with("FileMaker Personnel PS0002 on project P0001"),
      a_string_matching(/\AFileMaker Personnel PS0002 folded in from affiliation #\d+, which its end date, 2015-12-31, made identical to this one\.\z/)
    )
  end

  it "ends a row FileMaker gives no evidence for on December 31 of its start year, and says it's a stand-in" do
    personnel("PS0001", Status: "Inactive")

    end_imported

    affiliation = person.affiliations.sole
    expect(affiliation.end_date).to eq(Date.new(2015, 12, 31))
    expect(affiliation.comments.pluck(:body)).to include(
      "Ends 2015-12-31, from December 31 of the year they started (a stand-in). FileMaker recorded that they stopped, but not when."
    )
  end

  it "writes nothing on a dry run" do
    close_project("2022-06-30 00:00:00")
    personnel("PS0001", Status: "Inactive")
    AffiliationServices::ImportPersonnel.new(run: "test").call

    result = described_class.new(dry_run: true).call

    expect(result.results[:ended].size).to eq(1)
    expect(person.affiliations.sole).to have_attributes(end_date: nil, inactive: true)
    expect(person.affiliations.sole.comments.count).to eq(1)
  end

  it "leaves Active rows open and changes nothing on a rerun" do
    personnel("PS0001")
    personnel("PS0002", Status: "Inactive")
    end_imported

    expect { described_class.new.call }.not_to(change { Affiliation.order(:id).pluck(:end_date) })
    expect(Affiliation.find_by(filemaker_code: "PS0001").end_date).to be_nil
  end

  describe "an Inactive row on a project FileMaker never closed" do
    def workshop_log(fm_id, leader:, date:)
      FmWorkshopLog.create!(fm_id:, data: { "LeaderID" => leader, "ProjectID" => "P0001", "WorkshopDate" => date })
    end

    def ends_on
      person.affiliations.sole.end_date
    end

    it "is their own last workshop log on the project first" do
      personnel("PS0001", Status: "Inactive", DateTimeModified: "2021-02-05 21:11:53")
      workshop_log("W1", leader: "00006", date: "2019-11-12")
      workshop_log("W2", leader: "00006", date: "2020-01-28")
      workshop_log("W3", leader: "00999", date: "2022-06-01")

      result = end_imported

      expect(ends_on).to eq(Date.new(2020, 1, 28))
      expect(result.sources).to eq(own_log: 1)
    end

    it "is the day the row was last saved first when its notes say they left" do
      personnel("PS0001", Status: "Inactive", Notes: "No longer with organization", DateTimeModified: "2021-02-05 21:11:53")
      workshop_log("W1", leader: "00006", date: "2019-11-12")

      end_imported

      expect(ends_on).to eq(Date.new(2021, 2, 5))
    end

    it "falls back to the project's last workshop log by anyone" do
      personnel("PS0001", Status: "Inactive")
      workshop_log("W1", leader: "00999", date: "2018-04-09")

      end_imported

      expect(ends_on).to eq(Date.new(2018, 4, 9))
    end

    it "skips evidence dated before the row started" do
      personnel("PS0001", Status: "Inactive")
      workshop_log("W1", leader: "00006", date: "2014-06-01")

      end_imported

      expect(ends_on).to eq(Date.new(2015, 12, 31))
    end

    it "is the latest dated entry in their notes saying they stopped, ahead of every other clue" do
      close_project("2022-06-30 00:00:00")
      personnel("PS0001", Status: "Inactive", DateEntered: "2008-03-01 00:00:00",
                          Notes: "6/24/2013: No longer at the agency. Removed permissions. 10/15/2012: Now children's leader. Activated.")

      result = end_imported

      expect(ends_on).to eq(Date.new(2013, 6, 24))
      expect(result.sources).to eq(notes: 1)
    end

    it "reads a month and year in their notes as the 1st of that month" do
      personnel("PS0001", Status: "Inactive", DateEntered: "2008-03-01 00:00:00", Notes: "no longer at program 01/2011")

      end_imported

      expect(ends_on).to eq(Date.new(2011, 1, 1))
    end

    it "ignores an entry that's about starting" do
      personnel("PS0001", Status: "Inactive", Notes: "3/12/2013: Now children's leader. Activated and gave permissions.")

      end_imported

      expect(ends_on).to eq(Date.new(2015, 12, 31))
    end

    it "ends on the start date when their notes say the program never started" do
      personnel("PS0001", Status: "Inactive", Notes: "7/10/2015: Program never started. Removed permissions.")

      result = end_imported

      expect(person.affiliations.sole).to have_attributes(start_date: Date.new(2015, 3, 1), end_date: Date.new(2015, 3, 1))
      expect(result.sources).to eq(never_started: 1)
    end

    it "is never later than yesterday" do
      personnel("PS0001", Status: "Inactive", DateEntered: 3.days.ago.to_date.iso8601)

      end_imported

      expect(ends_on).to eq(Date.yesterday)
    end
  end
end
