require "rails_helper"

RSpec.describe AffiliationServices::PrimaryContactsFromAgencyCards do
  let!(:person) { create(:person, filemaker_code: "00006") }
  let!(:organization) { create(:organization, filemaker_code: "ORG00001, 00500") }

  after { Current.reset }

  def agency_card(fm_id = "00500", **data)
    FmRolodex.create!(fm_id:, data: { "isAgency__c" => "1", "OrgID" => "ORG00001", "PrimaryContactID" => "00006" }.merge(data.stringify_keys))
  end

  def run
    described_class.new.call
  end

  it "turns primary contact on for the contact's open affiliation at the agency's org" do
    job = create(:affiliation, person:, organization:)
    agency_card

    expect(run.results[:turned_on].size).to eq(1)
    expect(job.reload.primary_contact).to be(true)
    expect(job.comments.sole.body).to eq("Primary contact: the FileMaker agency card 00500 names them as its contact.")
  end

  it "writes nothing on a dry run" do
    job = create(:affiliation, person:, organization:)
    agency_card

    expect(described_class.new(dry_run: true).call.results[:turned_on].size).to eq(1)
    expect(job.reload.primary_contact).to be(false)
    expect(job.comments).to be_empty
  end

  it "leaves an ended affiliation alone and lists the contact" do
    ended = create(:affiliation, person:, organization:, inactive: true)
    agency_card

    expect(run.skip_reasons).to eq("they hold no open affiliation at the agency's org" => 1)
    expect(ended.reload.primary_contact).to be(false)
  end

  it "places the org by the card's OrgID when no org carries the card's own code" do
    organization.update!(filemaker_code: "ORG00001")
    job = create(:affiliation, person:, organization:)
    agency_card

    run

    expect(job.reload.primary_contact).to be(true)
  end

  it "skips a contact who wasn't imported" do
    agency_card(PrimaryContactID: "00999")

    expect(run.skip_reasons).to eq("contact wasn't imported as a person" => 1)
  end

  it "reads no person's card" do
    create(:affiliation, person:, organization:)
    agency_card(isAgency__c: "")

    expect(run.results.values.sum(&:size)).to eq(0)
  end

  it "changes nothing on a rerun" do
    create(:affiliation, person:, organization:)
    agency_card
    run

    expect(run.results.transform_values(&:size)).to include(turned_on: 0, unchanged: 1)
  end
end
