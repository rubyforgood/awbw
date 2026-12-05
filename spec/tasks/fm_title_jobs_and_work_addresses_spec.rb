require "rails_helper"
require "rake"

RSpec.describe "ADR-0011 layer 4 tasks" do
  before(:all) do
    Rails.application.load_tasks unless Rake::Task.task_defined?("fm:title_jobs_from_rolodex")
  end

  after { Current.reset }

  let!(:person) { create(:person, filemaker_code: "00200") }
  let!(:organization) { create(:organization, filemaker_code: "ORG00001") }

  before do
    Setting.create!(import_user: create(:user))
    FmRolodex.create!(fm_id: "00200", data: { "OrgID" => "ORG00001", "Title" => "Therapist", "WorksiteAddrsID" => "AD1" })
    FmAddress.create!(fm_id: "AD1", data: { "RolodexID" => "00200", "AddrsLine1" => "12 Oak St", "AddrsCity" => "Ojai", "AddrsState" => "CA" })
  end

  around do |example|
    ENV["DRY_RUN"] = "false"
    example.run
  ensure
    ENV.delete("DRY_RUN")
    ENV.delete("RUN")
  end

  def run_task(name)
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

  it "titles a job from the card, points it at the card's work address, and saves each report" do
    output = run_task("fm:title_jobs_from_rolodex")
    expect(person.affiliations.sole).to have_attributes(organization:, type: "job", title: "Therapist")
    expect(output).to include("Created", "fm:undo_title_jobs_from_rolodex RUN=")

    run_task("fm:link_work_addresses")
    expect(person.affiliations.sole.organization_address.street_address).to eq("12 Oak St")
    expect(ActiveStorage::Blob.last.download).to include("== Result ==", "Linked")
  end

  it "turns primary contact on for the person an agency card names" do
    job = create(:affiliation, person:, organization:)
    FmRolodex.create!(fm_id: "00500", data: { "isAgency__c" => "1", "OrgID" => "ORG00001", "PrimaryContactID" => "00200" })

    output = run_task("fm:primary_contacts_from_agency_cards")

    expect(job.reload.primary_contact).to be(true)
    expect(output).to include("Turned on")
  end

  it "writes nothing on a dry run of any layer 4 task" do
    ENV["DRY_RUN"] = "true"
    job = create(:affiliation, person:, organization:)
    FmRolodex.create!(fm_id: "00500", data: { "isAgency__c" => "1", "OrgID" => "ORG00001", "PrimaryContactID" => "00200" })

    %w[fm:title_jobs_from_rolodex fm:primary_contacts_from_agency_cards fm:link_work_addresses].each { |task| run_task(task) }

    expect(job.reload).to have_attributes(title: nil, primary_contact: false, organization_address_id: nil)
    expect(organization.addresses).to be_empty
  end

  it "takes one titling run's new jobs back" do
    run = run_task("fm:title_jobs_from_rolodex")[/RUN=(\S+)/, 1]
    ENV["RUN"] = run

    run_task("fm:undo_title_jobs_from_rolodex")

    expect(person.affiliations).to be_empty
  end
end
