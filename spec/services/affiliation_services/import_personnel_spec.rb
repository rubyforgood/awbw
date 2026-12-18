require "rails_helper"

RSpec.describe AffiliationServices::ImportPersonnel do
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

  def import
    described_class.new(run: "fm-import-personnel-test").call
  end

  it "writes nothing on a dry run, its create events included" do
    personnel("PS0001")

    expect(described_class.new(run: "fm-import-personnel-test", dry_run: true).call.results[:created].size).to eq(1)
    expect(Affiliation.count).to eq(0)
    expect(Ahoy::Event.count).to eq(0)
  end

  describe "a row with no open question" do
    it "makes an Active Leader an open, primary-contact Facilitator from the day it was entered" do
      personnel("PS0001")

      expect(import.results[:created].size).to eq(1)
      expect(person.affiliations.sole).to have_attributes(
        organization: program, type: "facilitator", filemaker_code: "PS0001", primary_contact: true,
        start_date: Date.new(2015, 3, 1), end_date: nil, inactive: false, event_registration_id: nil
      )
    end

    it "flags an Inactive row inactive and leaves its end date for layer 2" do
      close_project("2022-06-30 00:00:00")
      personnel("PS0001", Status: "Inactive", Role: "Assistant")

      import

      expect(person.affiliations.sole).to have_attributes(end_date: nil, inactive: true, primary_contact: false)
    end

    it "records the role, status and notes FileMaker gave in a comment" do
      personnel("PS0001", Role: "Liaison", Notes: "Runs Tuesday groups")

      import

      expect(person.affiliations.sole.comments.sole).to have_attributes(
        topic: "FileMaker import",
        body: "FileMaker Personnel PS0001 on project P0001: role Liaison, status Active. Notes: \"Runs Tuesday groups\""
      )
    end

    it "credits the staff FileMaker named, else the import user, and keeps FileMaker's dates" do
      staff = create(:user)
      create(:staff_alias, name: "Dana Whitfield", user: staff)
      personnel("PS0001", EnteredBy: "Dana Whitfield", ModifiedBy: "Nobody Recorded", DateTimeModified: "2021-02-05 21:11:53")

      result = import

      expect(person.affiliations.sole).to have_attributes(
        created_by_id: staff.id, updated_by_id: import_user.id,
        created_at: Date.new(2015, 3, 1).in_time_zone, updated_at: Date.new(2021, 2, 5).in_time_zone
      )
      expect(result.unmatched_staff).to eq("Nobody Recorded" => 1)
    end

    it "skips a row already imported on a rerun" do
      personnel("PS0001")
      import

      expect(import.results[:already_imported].size).to eq(1)
      expect(person.affiliations.count).to eq(1)
    end
  end

  describe "a Facilitator affiliation the portal already holds" do
    it "adds the row beside it, for layer 5 to fold" do
      existing = create(:affiliation, person:, organization: program, type: "facilitator", start_date: nil, end_date: nil)
      personnel("PS0001")

      expect(import.results[:created].size).to eq(1)
      expect(existing.reload.filemaker_code).to be_nil
      expect(person.affiliations.count).to eq(2)
    end

    it "joins a row to its exact twin, which Affiliation won't save twice" do
      personnel("PS0001", Status: "Inactive")
      personnel("PS0002", Status: "Inactive")

      result = import

      expect(person.affiliations.sole.filemaker_codes).to contain_exactly("PS0001", "PS0002")
      expect(result.results[:merged].size).to eq(1)
    end
  end

  describe "activity" do
    after { Current.reset }

    it "logs one create event per new affiliation, dated, credited as FileMaker recorded it, and tagged with the run" do
      staff = create(:user)
      create(:staff_alias, name: "Dana Whitfield", user: staff)
      personnel("PS0001", EnteredBy: "Dana Whitfield", Notes: "Runs Tuesday groups")

      import

      event = Ahoy::Event.sole
      expect(event).to have_attributes(name: "create.affiliation", user_id: staff.id, time: Date.new(2015, 3, 1).in_time_zone)
      expect(event.properties).to include("resource_id" => person.affiliations.sole.id, "source" => "fm_import_personnel",
                                          "run" => "fm-import-personnel-test")
    end
  end

  describe "a status FileMaker garbled" do
    {
      "Suspended" => [ { Status: "Suspended" }, "Suspended" ],
      "a blank status whose notes say they stopped" => [ { Status: "", Notes: "3/2/17: no longer with agency" }, "notes say they stopped" ],
      "a blank status on a project that closed" => [ { Status: "" }, "project closed 2016-05-24" ],
      "Inactive typed into the middle of Active" => [ { Status: "acinactivetive" }, "Inactive typed over the old status" ]
    }.each do |description, (data, why)|
      it "reads #{description} as Inactive and says why" do
        close_project("2016-05-24 00:00:00") if why.start_with?("project closed")
        personnel("PS0001", DateEntered: "2015-03-01 00:00:00", **data)

        expect(import.results[:created].size).to eq(1)
        affiliation = person.affiliations.sole
        expect(affiliation.inactive).to be(true)
        expect(affiliation.comments.sole.body).to end_with("Status read as Inactive: #{why}.")
      end
    end

    it "reads Active typed into the middle of Inactive as Active" do
      personnel("PS0001", Status: "inactivactivee")

      import

      expect(person.affiliations.sole.inactive).to be(false)
    end
  end

  describe "a row with an open question" do
    {
      "a status that's neither Active nor Inactive" => [ { Status: "ActiveInactive" }, "status is neither Active nor Inactive" ],
      "a blank start date" => [ { DateEntered: "" }, "no readable start date" ],
      "a start date before 1990" => [ { DateEntered: "10/23/0209" }, "start date before 1990" ],
      "a person with no Rolodex card in the archive" => [ { PersonID: "99999" }, "no Rolodex card for the person in the FileMaker archive" ],
      "no project" => [ { ProjectID: "" }, "names no project" ],
      "a project no org carries" => [ { ProjectID: "P0404" }, "no org carries the project code" ]
    }.each do |description, (data, reason)|
      it "skips #{description} and reports why" do
        personnel("PS0001", **data)

        result = import

        expect(person.affiliations).to be_empty
        expect(result.skip_reasons).to eq(reason => 1)
      end
    end

    it "skips a person whose Rolodex card the people import never brought in" do
      FmRolodex.create!(fm_id: "00888", data: { "FirstName" => "Ada", "LastName" => "Lovelace" })
      personnel("PS0001", PersonID: "00888")

      expect(import.skip_reasons).to eq("person wasn't imported" => 1)
    end

    it "skips a row naming an agency card, which is an organization, not a person" do
      FmRolodex.create!(fm_id: "00777", data: { "isAgency__c" => "1", "Organization" => "Harbor House" })
      personnel("PS0001", PersonID: "00777")

      expect(import.skip_reasons).to eq("names an agency card, not a person" => 1)
    end

    it "skips a project whose code is on several orgs" do
      create(:organization, filemaker_code: "P0001")
      personnel("PS0001")

      expect(import.skip_reasons).to eq("project code is on several orgs" => 1)
    end

    it "skips an Active row on a closed project" do
      close_project("2023-01-31 00:00:00")
      personnel("PS0001")

      expect(import.skip_reasons).to eq("Active in FileMaker, but its project is closed" => 1)
    end
  end
end
