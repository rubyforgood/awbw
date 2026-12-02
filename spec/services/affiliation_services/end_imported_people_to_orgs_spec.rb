require "rails_helper"

RSpec.describe AffiliationServices::EndImportedPeopleToOrgs do
  let!(:person) { create(:person) }
  let!(:organization) { create(:organization) }

  after { Current.reset }

  def imported_job(fm_id, notes:, saved: "2023-05-10 14:02:11", **attributes)
    FmPeopleToOrganization.create!(fm_id:, data: { "Notes" => notes, "ModificationTimeStamp" => saved })
    create(:affiliation, person:, organization:, type: "job", start_date: nil, end_date: nil, inactive: true,
                         filemaker_code: fm_id, **attributes)
  end

  it "ends a job on the day FileMaker last saved the row saying they'd left, and says so" do
    job = imported_job("67001", notes: "No longer with organization")

    result = described_class.new.call

    expect(job.reload).to have_attributes(end_date: Date.new(2023, 5, 10), inactive: true)
    expect(job.comments.pluck(:body)).to include(
      "Ends 2023-05-10, the day FileMaker last saved the row saying they'd left. FileMaker recorded that they left, but not when."
    )
    expect(result.results[:ended].size).to eq(1)
  end

  it "writes nothing on a dry run" do
    job = imported_job("67001", notes: "No longer with organization")

    expect(described_class.new(dry_run: true).call.results[:ended].size).to eq(1)
    expect(job.reload.end_date).to be_nil
    expect(job.comments).to be_empty
  end

  it "takes the latest save when several of the job's rows say they left" do
    job = imported_job("67001", notes: "No longer with organization", title: "Advocate")
    FmPeopleToOrganization.create!(fm_id: "67002", data: { "Notes" => "Left in 2016", "ModificationTimeStamp" => "2024-01-15 09:00:00" })
    job.update!(filemaker_code: "67001, 67002")

    described_class.new.call

    expect(job.reload.end_date).to eq(Date.new(2024, 1, 15))
  end

  it "lists a job with no left note to date it from" do
    job = imported_job("67001", notes: "")

    result = described_class.new.call

    expect(job.reload.end_date).to be_nil
    expect(result.results[:no_evidence].size).to eq(1)
  end

  it "changes nothing on a rerun or on portal jobs" do
    imported_job("67001", notes: "No longer with organization")
    create(:affiliation, person:, organization:, type: "job", title: "Therapist", inactive: true, end_date: nil)
    described_class.new.call

    expect { described_class.new.call }.not_to(change { Affiliation.order(:id).pluck(:end_date) })
    expect(described_class.new.candidates).to be_empty
  end
end
