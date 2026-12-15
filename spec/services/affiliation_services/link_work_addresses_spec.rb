require "rails_helper"

RSpec.describe AffiliationServices::LinkWorkAddresses do
  let!(:person) { create(:person, filemaker_code: "00006") }
  let!(:organization) { create(:organization, filemaker_code: "ORG00001") }

  before { Setting.create!(import_user: create(:user)) }

  after { Current.reset }

  def card(**data)
    FmRolodex.create!(fm_id: "00006", data: { "OrgID" => "ORG00001" }.merge(data.stringify_keys))
  end

  def work_address(fm_id = "AD1", **data)
    FmAddress.create!(fm_id:, data: { "RolodexID" => "00006", "AddrsType" => "Work", "AddrsLine1" => "12 Oak St", "AddrsCity" => "Ojai",
                                      "AddrsState" => "CA", "AddrsPostalCode" => "93023" }.merge(data.stringify_keys))
  end

  def run
    described_class.new.call
  end

  # An import-made row, as layers 1 and 3 leave it: a create event names it.
  def imported(affiliation)
    properties = Analytics::EventBuilder.lifecycle("create", affiliation)[:properties].merge(source: "fm_import_personnel")
    Ahoy::Tracker.new.track("create.affiliation", properties)
    affiliation
  end

  it "adds the card's work address to the org and points their affiliation there at it" do
    job = create(:affiliation, person:, organization:)
    work_address
    card

    expect(run.results[:linked].size).to eq(1)
    address = organization.addresses.sole
    expect(address).to have_attributes(street_address: "12 Oak St", city: "Ojai", address_type: "work", filemaker_code: "AD1", primary: true)
    expect(job.reload.organization_address).to eq(address)
  end

  it "writes nothing on a dry run" do
    job = create(:affiliation, person:, organization:)
    work_address
    card

    expect(described_class.new(dry_run: true).call.results[:linked].size).to eq(1)
    expect(organization.addresses).to be_empty
    expect(job.reload.organization_address).to be_nil
  end

  it "joins the address the org already holds on the same street, taking its code" do
    held = create(:address, addressable: organization, street_address: "12 Oak St", city: "Ojai")
    create(:address, addressable: organization)
    job = create(:affiliation, person:, organization:)
    work_address
    card

    run

    expect(held.reload.filemaker_code).to eq("AD1")
    expect(job.reload.organization_address).to eq(held)
  end

  it "moves an import-made affiliation off the org's sole address it defaulted to" do
    sole = create(:address, addressable: organization, street_address: "1 Main St")
    job = imported(create(:affiliation, person:, organization:))
    expect(job.organization_address).to eq(sole)
    work_address
    card

    run

    expect(job.reload.organization_address.street_address).to eq("12 Oak St")
  end

  it "leaves a comment on each affiliation it points, naming the address it replaced" do
    sole = create(:address, addressable: organization, street_address: "1 Main St")
    job = imported(create(:affiliation, person:, organization:))
    work_address
    card

    run

    comment = job.comments.sole
    expect(comment.topic).to eq(AffiliationServices::PersonnelImportNote::COMMENT_TOPIC)
    expect(comment.body).to include("12 Oak St", "Rolodex card 00006", "address AD1", "Was #{sole.name.squish} (address ##{sole.id})")
  end

  it "says the affiliation had no address when it fills a blank" do
    job = create(:affiliation, person:, organization:)
    work_address
    card

    run

    expect(job.comments.sole.body).to include("Was blank")
  end

  it "comments only once across reruns" do
    job = create(:affiliation, person:, organization:)
    work_address
    card

    2.times { run }

    expect(job.comments.count).to eq(1)
  end

  it "leaves an address staff gave a portal affiliation" do
    chosen = create(:address, addressable: organization, street_address: "1 Main St")
    job = create(:affiliation, person:, organization:, organization_address: chosen)
    work_address
    card

    run

    expect(job.reload.organization_address).to eq(chosen)
  end

  it "points them at the worksite before another work address" do
    job = create(:affiliation, person:, organization:)
    work_address("AD1")
    work_address("AD2", AddrsType: "Home", AddrsLine1: "9 Elm St")
    card(WorksiteAddrsID: "AD2")

    run

    expect(job.reload.organization_address.street_address).to eq("9 Elm St")
    expect(organization.addresses.pluck(:street_address)).to contain_exactly("9 Elm St", "12 Oak St")
  end

  it "lands at the one org they're affiliated with when the card names another" do
    elsewhere = create(:organization)
    job = create(:affiliation, person:, organization: elsewhere)
    work_address
    card(OrgID: "ORG00404")

    run

    expect(job.reload.organization_address.addressable).to eq(elsewhere)
  end

  it "skips an address naming no org they're affiliated with when they're at several" do
    create(:affiliation, person:, organization: create(:organization))
    create(:affiliation, person:, organization: create(:organization))
    work_address
    card(OrgID: "ORG00404")

    expect(run.skip_reasons).to eq("names no org they're affiliated with, and they're affiliated with several" => 1)
  end

  it "skips a person with no affiliation" do
    work_address
    card

    expect(run.skip_reasons).to eq("they hold no affiliation" => 1)
  end

  it "reads no home address" do
    create(:affiliation, person:, organization:)
    work_address(AddrsType: "Home")
    card

    expect(run.results.values.sum(&:size)).to eq(0)
  end

  it "changes nothing on a rerun" do
    create(:affiliation, person:, organization:)
    work_address
    card
    run

    expect(run.results.transform_values(&:size)).to include(linked: 0, unchanged: 1)
    expect(organization.addresses.count).to eq(1)
  end
end
