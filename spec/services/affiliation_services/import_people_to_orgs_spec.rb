require "rails_helper"

RSpec.describe AffiliationServices::ImportPeopleToOrgs do
  let!(:person) { create(:person, filemaker_code: "00006") }
  let!(:program) { create(:organization, filemaker_code: "ORG00001, P0001") }
  let!(:import_user) { create(:user) }

  before do
    Setting.create!(import_user:)
    FmProject.create!(fm_id: "P0001", data: { "OrgID" => "ORG00001" })
    FmPersonnel.create!(fm_id: "PS0001", data: { "PersonID" => "00006", "ProjectID" => "P0001" })
  end

  after { Current.reset }

  def job_row(fm_id, **data)
    FmPeopleToOrganization.create!(fm_id:, data: { "PersonID" => "00006", "OrgID" => "ORG00001", "DateEntered" => "2022-03-01 00:00:00",
                                                   "ModificationTimeStamp" => "2023-05-10 14:02:11" }.merge(data.stringify_keys))
  end

  def import
    described_class.new(run: "fm-import-people-to-orgs-test").call
  end

  describe "a row that names one person and one org" do
    it "makes a job affiliation with no start date, added the day FileMaker entered it" do
      job_row("67001", Title: "  Case   Manager ")

      expect(import.results[:created].size).to eq(1)
      expect(person.affiliations.sole).to have_attributes(
        organization: program, type: "job", title: "Case Manager", filemaker_code: "67001", start_date: nil, end_date: nil,
        inactive: false, primary_contact: false, created_at: Date.new(2022, 3, 1).in_time_zone, updated_at: Date.new(2023, 5, 10).in_time_zone
      )
    end

    it "makes an untitled row an untitled job affiliation" do
      job_row("67001")

      import

      expect(person.affiliations.sole).to have_attributes(type: "job", title: nil)
    end

    it "keeps a lowercase facilitator title as a job" do
      job_row("67001", Title: "facilitator")

      import

      expect(person.affiliations.sole).to have_attributes(type: "job", title: "facilitator")
    end

    it "flags a row whose notes say the person left inactive and leaves its end date for the end step" do
      job_row("67001", Notes: "No longer with organization")

      import

      expect(person.affiliations.sole).to have_attributes(inactive: true, end_date: nil)
    end

    it "records the title and notes in a comment" do
      job_row("67001", Title: "Therapist", Notes: "No longer with organization")

      import

      expect(person.affiliations.sole.comments.sole).to have_attributes(
        topic: "FileMaker import",
        body: "FileMaker people-to-organizations 67001 at ORG00001: title Therapist. Notes: \"No longer with organization\""
      )
    end

    it "credits both stamps to the staff who last saved the row" do
      staff = create(:user)
      create(:staff_alias, name: "Dana Whitfield", user: staff)
      job_row("67001", ModifiedBy: "Dana Whitfield")

      import

      expect(person.affiliations.sole).to have_attributes(created_by_id: staff.id, updated_by_id: staff.id)
    end

    it "skips a row already imported on a rerun" do
      job_row("67001")
      import

      expect(import.results[:already_imported].size).to eq(1)
      expect(person.affiliations.count).to eq(1)
    end

    it "joins two rows that would make the same job affiliation" do
      job_row("67001", Title: "Advocate")
      job_row("67002", Title: "Advocate")

      result = import

      expect(person.affiliations.sole.filemaker_codes).to contain_exactly("67001", "67002")
      expect(result.results[:merged].size).to eq(1)
    end

    it "takes the code onto the portal's identical undated job affiliation" do
      portal = create(:affiliation, person:, organization: program, type: "job", title: "Advocate", start_date: nil, end_date: nil)
      job_row("67001", Title: "Advocate")

      import

      expect(portal.reload.filemaker_code).to eq("67001")
      expect(person.affiliations.count).to eq(1)
    end

    it "logs one create event, dated and tagged with the run" do
      job_row("67001")

      import

      expect(Ahoy::Event.sole).to have_attributes(name: "create.affiliation", user_id: import_user.id, time: Date.new(2022, 3, 1).in_time_zone)
      expect(Ahoy::Event.sole.properties).to include("source" => "fm_import_people_to_orgs", "run" => "fm-import-people-to-orgs-test")
    end
  end

  describe "rows imported and listed for staff" do
    it "lists someone with no Personnel row at the organization" do
      FmPersonnel.delete_all
      job_row("67001")

      result = import

      expect(person.affiliations.count).to eq(1)
      expect(result.flagged).to eq(described_class::NO_PERSONNEL => [ "67001 00006 at ORG00001" ])
    end

    it "lists an open row whose Rolodex card names another organization" do
      FmRolodex.create!(fm_id: "00006", data: { "FirstName" => "Ada", "OrgID" => "ORG00099" })
      job_row("67001")
      job_row("67002", Title: "Therapist", Notes: "No longer with organization")

      result = import

      expect(person.affiliations.count).to eq(2)
      expect(result.flagged).to eq(described_class::CARD_ELSEWHERE => [ "67001 00006 at ORG00001" ])
    end
  end

  describe "an organization code on several orgs" do
    let!(:sibling) { create(:organization, name: "Harbor House Women's", filemaker_code: "ORG00001, P0002") }

    it "places the row at the one carrying a project the person staffed" do
      job_row("67001")

      result = import

      expect(person.affiliations.sole.organization).to eq(program)
      expect(result.placements).to eq("a project they staffed" => 1)
    end

    it "places the row at the one named … Combined when nothing of the person's says" do
      FmPersonnel.delete_all
      combined = create(:organization, name: "Harbor House Combined", filemaker_code: "ORG00001, P0003")
      job_row("67001")

      import

      expect(person.affiliations.sole.organization).to eq(combined)
    end

    it "sends the row to staff when the person's own clues name several of the orgs" do
      FmPersonnel.create!(fm_id: "PS0002", data: { "PersonID" => "00006", "ProjectID" => "P0002" })
      job_row("67001")

      result = import

      expect(person.affiliations).to be_empty
      expect(result.skip_reasons).to eq("organization code is on several orgs, and no clue settles which" => 1)
    end
  end

  describe "a row it can't place" do
    it "skips a person the people import never brought in" do
      FmRolodex.create!(fm_id: "00888", data: { "FirstName" => "Ada", "LastName" => "Lovelace" })
      job_row("67001", PersonID: "00888")

      expect(import.skip_reasons).to eq("person wasn't imported" => 1)
    end

    it "skips a row naming an agency card" do
      FmRolodex.create!(fm_id: "00777", data: { "isAgency__c" => "1", "Organization" => "Harbor House" })
      job_row("67001", PersonID: "00777")

      expect(import.skip_reasons).to eq("names an agency card, not a person" => 1)
    end

    it "skips an organization no portal org carries" do
      job_row("67001", OrgID: "ORG00404")

      expect(import.skip_reasons).to eq("organization wasn't imported" => 1)
    end
  end
end
