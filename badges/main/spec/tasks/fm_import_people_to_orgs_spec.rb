require "rails_helper"
require "rake"

RSpec.describe "fm:import_people_to_orgs" do
  before(:all) do
    Rails.application.load_tasks unless Rake::Task.task_defined?("fm:import_people_to_orgs")
  end

  after { Current.reset }

  let!(:person) { create(:person, filemaker_code: "00200") }
  let!(:organization) { create(:organization, filemaker_code: "ORG00001") }

  before do
    Setting.create!(import_user: create(:user))
    FmPeopleToOrganization.create!(fm_id: "67001", data: { "PersonID" => "00200", "OrgID" => "ORG00001", "Title" => "Therapist",
                                                           "Notes" => "No longer with organization", "DateEntered" => "2022-03-01 00:00:00",
                                                           "ModificationTimeStamp" => "2023-05-10 14:02:11" })
    FmPeopleToOrganization.create!(fm_id: "67002", data: { "PersonID" => "00200", "OrgID" => "ORG00404", "DateEntered" => "2022-03-01 00:00:00" })
  end

  around do |example|
    ENV["DRY_RUN"] = "false"
    example.run
  ensure
    ENV.delete("DRY_RUN")
    ENV.delete("RUN")
  end

  def run_task(name = "fm:import_people_to_orgs")
    output = StringIO.new
    original_stdout = $stdout
    $stdout = output
    Rake::Task[name].reenable
    Rake::Task[name].invoke
    output.string
  rescue SystemExit => e
    raise "#{name} aborted: #{e.message}"
  ensure
    $stdout = original_stdout
  end

  it "imports the rows it can, lists the ones it skipped and those for staff to check, and saves the report" do
    output = run_task

    expect(person.affiliations.sole).to have_attributes(organization:, type: "job", title: "Therapist", inactive: true, end_date: nil)
    expect(output).to include("organization wasn't imported", "67002", "Imported, for staff to check", "Titles read")
    expect(ActiveStorage::Blob.last.download).to include("== Result ==", "Skipped, by reason")
  end

  it "logs one summary event for the run, under the people-to-organizations source" do
    run_task

    summary = Ahoy::Event.find_by!(name: "import.affiliation")
    expect(summary.properties).to include("source" => "fm_import_people_to_orgs", "created" => 1, "skipped" => 1)
    expect(summary.properties["run"]).to start_with("fm-import-people-to-orgs-")
  end

  it "ends the imported row as its own step, then dedupes as another" do
    run_task

    expect(run_task("fm:end_imported_people_to_orgs")).to include("Dating the end of 1 imported job affiliations")
    expect(person.affiliations.sole.end_date).to eq(Date.new(2023, 5, 10))
    expect(run_task("fm:dedupe_imported_people_to_orgs")).to include("Checking 0 person-and-org pairs")
  end

  it "takes a run back" do
    run_task
    ENV["RUN"] = Ahoy::Event.find_by!(name: "import.affiliation").properties["run"]

    expect(run_task("fm:undo_import_people_to_orgs")).to match(/Deleted\s+1/)
    expect(person.affiliations).to be_empty
  end

  it "writes nothing on a dry run" do
    ENV["DRY_RUN"] = "true"

    expect(run_task).to include("DRY RUN")
    expect(Affiliation.count).to eq(0)
  end
end
