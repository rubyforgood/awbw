require "rails_helper"

RSpec.describe AffiliationServices::UndoImportPersonnel do
  let!(:person) { create(:person, filemaker_code: "00006") }
  let!(:program) { create(:organization, filemaker_code: "ORG00001, P0001") }

  before do
    Setting.create!(import_user: create(:user))
    FmProject.create!(fm_id: "P0001", data: { "OrgID" => "ORG00001" })
    { "PS0001" => "2015-03-01 00:00:00", "PS0002" => "2018-06-01 00:00:00" }.each do |fm_id, entered|
      FmPersonnel.create!(fm_id:, data: { "PersonID" => "00006", "ProjectID" => "P0001", "Role" => "Leader",
                                          "Status" => "Inactive", "DateEntered" => entered })
    end
    AffiliationServices::ImportPersonnel.new(run: "run-a").call
  end

  after { Current.reset }

  it "deletes the affiliations one run created, with their import comments" do
    undo = described_class.new(run: "run-a").call

    expect(undo.results[:deleted].size).to eq(2)
    expect(Affiliation.count).to eq(0)
    expect(Comment.where(commentable_type: "Affiliation")).to be_empty
  end

  it "writes nothing on a dry run" do
    expect(described_class.new(run: "run-a", dry_run: true).call.results[:deleted].size).to eq(2)
    expect(Affiliation.count).to eq(2)
  end

  it "keeps one tied to a registration since, and lists it" do
    kept = Affiliation.find_by!(filemaker_code: "PS0001")
    kept.update_columns(event_registration_id: create(:event_registration, registrant: person).id)

    undo = described_class.new(run: "run-a").call

    expect(undo.results[:kept]).to eq([ "##{kept.id} PS0001" ])
    expect(Affiliation.pluck(:id)).to eq([ kept.id ])
  end

  it "touches nothing for another run" do
    expect(described_class.new(run: "run-b").call.results[:deleted]).to be_empty
    expect(Affiliation.count).to eq(2)
  end

  it "takes back a people-to-organizations run through its archive" do
    create(:organization, filemaker_code: "ORG00002")
    FmPeopleToOrganization.create!(fm_id: "67001", data: { "PersonID" => "00006", "OrgID" => "ORG00002", "DateEntered" => "2022-03-01 00:00:00" })
    AffiliationServices::ImportPeopleToOrgs.new(run: "run-jobs").call

    undo = described_class.new(run: "run-jobs", archive: FmPeopleToOrganization).call

    expect(undo.results[:deleted].size).to eq(1)
    expect(person.affiliations.jobs).to be_empty
    expect(person.affiliations.facilitators.count).to eq(2)
  end
end
