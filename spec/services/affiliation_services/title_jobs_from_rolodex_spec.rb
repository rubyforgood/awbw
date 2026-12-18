require "rails_helper"

RSpec.describe AffiliationServices::TitleJobsFromRolodex do
  let!(:person) { create(:person, filemaker_code: "00006") }
  let!(:organization) { create(:organization, filemaker_code: "ORG00001") }

  before { Setting.create!(import_user: create(:user)) }

  after { Current.reset }

  def card(fm_id = "00006", **data)
    FmRolodex.create!(fm_id:, data: { "OrgID" => "ORG00001", "Title" => "Program Manager", "DateEntered" => "2015-04-01 00:00:00",
                                      "DateTimeModified" => "2021-06-02 10:00:00" }.merge(data.stringify_keys))
  end

  def run
    described_class.new(run: "fm-title-jobs-from-rolodex-test").call
  end

  it "titles the untitled job they hold at the card's org" do
    job = create(:affiliation, person:, organization:, title: nil)
    card

    expect(run.results[:titled].size).to eq(1)
    expect(job.reload.title).to eq("Program Manager")
    expect(job.comments.sole.body).to eq("Titled Program Manager from their FileMaker Rolodex card 00006, which names ORG00001.")
  end

  it "writes nothing on a dry run" do
    card

    expect(described_class.new(run: "fm-title-jobs-from-rolodex-test", dry_run: true).call.results[:created].size).to eq(1)
    expect(Affiliation.count).to eq(0)
    expect(Ahoy::Event.count).to eq(0)
  end

  it "titles the open untitled job before an ended one" do
    ended = create(:affiliation, person:, organization:, title: nil, inactive: true)
    open = create(:affiliation, person:, organization:, title: nil)
    card

    run

    expect([ open.reload.title, ended.reload.title ]).to eq([ "Program Manager", nil ])
  end

  it "makes an open titled job with no start date when they hold no job there" do
    card

    expect(run.results[:created].size).to eq(1)
    expect(person.affiliations.sole).to have_attributes(
      organization:, type: "job", title: "Program Manager", start_date: nil, end_date: nil, inactive: false,
      created_at: Date.new(2021, 6, 2).in_time_zone
    )
  end

  it "makes an open untitled job when a card with no title names an org they hold nothing at" do
    card(Title: "")

    expect(run.results[:created].size).to eq(1)
    job = person.affiliations.sole
    expect(job).to have_attributes(organization:, type: "job", title: nil, start_date: nil, end_date: nil, inactive: false)
    expect(job.comments.sole.body).to eq(
      "From their FileMaker Rolodex card 00006 at ORG00001, which gives no title: they work there in a role FileMaker didn't record. " \
      "FileMaker doesn't record when they started."
    )
    expect(Ahoy::Event.find_by(name: "create.affiliation").properties).to include("run" => "fm-title-jobs-from-rolodex-test")
  end

  it "ends the untitled job on the day the card was last saved when the card marks them Inactive or Deceased" do
    card(Title: "", Status: "Deceased")

    run

    expect(person.affiliations.sole).to have_attributes(title: nil, inactive: true, end_date: Date.new(2021, 6, 2))
    expect(person.affiliations.sole.comments.sole.body).to end_with(
      "The card marks them Deceased, so it ends 2021-06-02, the day FileMaker last saved the card."
    )
  end

  it "leaves a card with no title alone when they already hold an affiliation at its org" do
    create(:affiliation, :facilitator, person:, organization:)
    card(Title: "")

    expect(run.results[:already_affiliated].size).to eq(1)
    expect(person.affiliations.count).to eq(1)
  end

  it "lists a new job made where everything else they hold has ended" do
    create(:affiliation, :facilitator, person:, organization:, start_date: Date.new(2015, 1, 1), end_date: Date.new(2016, 1, 1))
    card

    expect(run.flagged[described_class::NOTHING_OPEN]).to eq([ "00006 at ORG00001" ])
  end

  it "leaves a job already holding the title, so a rerun changes nothing" do
    create(:affiliation, person:, organization:, title: "program manager")
    card

    expect(run.results[:already_titled].size).to eq(1)
    expect(person.affiliations.count).to eq(1)
  end

  it "skips a card titled Facilitator" do
    card(Title: "Facilitator")

    expect(run.skip_reasons).to eq("titled Facilitator, which only Personnel makes" => 1)
  end

  it "skips a card whose person wasn't imported" do
    card("00999")

    expect(run.skip_reasons).to eq("person wasn't imported" => 1)
  end

  it "reads no agency card" do
    card(isAgency__c: "1")

    expect(run.results.values.sum(&:size)).to eq(0)
  end

  it "places an org code on several orgs at the one they're affiliated with" do
    other = create(:organization, filemaker_code: "ORG00001")
    create(:affiliation, :facilitator, person:, organization: other)
    card

    run

    expect(person.affiliations.jobs.sole.organization).to eq(other)
  end

  it "logs a create event per new job, tagged with the run" do
    card

    run

    event = Ahoy::Event.find_by(name: "create.affiliation")
    expect(event.properties).to include("source" => "fm_title_jobs_from_rolodex", "run" => "fm-title-jobs-from-rolodex-test")
  end
end
