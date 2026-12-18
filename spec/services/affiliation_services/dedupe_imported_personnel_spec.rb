require "rails_helper"

RSpec.describe AffiliationServices::DedupeImportedPersonnel do
  let!(:person) { create(:person) }
  let!(:organization) { create(:organization) }

  after { Current.reset }

  def facilitator(**attributes)
    create(:affiliation, person:, organization:, type: "facilitator", **attributes)
  end

  def dedupe
    described_class.new.call
  end

  it "folds an imported row into the portal one for the same stretch, keeping the portal's dates" do
    training = facilitator(start_date: Date.new(2015, 3, 20), end_date: nil, primary_contact: false)
    imported = facilitator(start_date: Date.new(2015, 3, 1), end_date: nil, filemaker_code: "PS0001", primary_contact: true)
    imported.comments.create!(topic: "FileMaker import", body: "FileMaker Personnel PS0001 on project P0001.")

    result = dedupe

    expect(Affiliation.exists?(imported.id)).to be(false)
    expect(training.reload).to have_attributes(start_date: Date.new(2015, 3, 20), filemaker_code: "PS0001", primary_contact: true)
    expect(training.comments.pluck(:body)).to include("FileMaker Personnel PS0001 on project P0001.")
    expect(result.results[:merged].size).to eq(1)
  end

  it "leaves the per-merge detail out of the Rails log, since the report lists each merge" do
    facilitator(start_date: Date.new(2015, 3, 20), end_date: nil)
    facilitator(start_date: Date.new(2015, 3, 24), end_date: nil, filemaker_code: "PS0002")
    allow(Rails.logger).to receive(:info).and_call_original

    dedupe

    expect(Rails.logger).not_to have_received(:info).with(/\AMERGE /)
  end

  it "moves a portal start on the 1st to the imported date in the same month" do
    portal = facilitator(start_date: Date.new(2021, 5, 1), end_date: nil)
    imported = facilitator(start_date: Date.new(2021, 5, 19), end_date: nil, filemaker_code: "PS0008")

    dedupe

    expect(portal.reload.start_date).to eq(Date.new(2021, 5, 19))
    expect(portal.comments.pluck(:body)).to include(
      "FileMaker Personnel PS0008 folded into this affiliation; its start moved from 2021-05-01 to FileMaker's 2021-05-19. " \
      "The folded affiliation ##{imported.id} had start 2021-05-19, no end."
    )
  end

  it "keeps a portal start on the 1st when the imported date is in another month" do
    portal = facilitator(start_date: Date.new(2021, 5, 1), end_date: nil)
    imported = facilitator(start_date: Date.new(2021, 4, 19), end_date: nil, filemaker_code: "PS0009")

    dedupe

    expect(portal.reload.start_date).to eq(Date.new(2021, 5, 1))
    expect(portal.comments.pluck(:body)).to include(
      "FileMaker Personnel PS0009 folded into this affiliation; it keeps its own dates. " \
      "The folded affiliation ##{imported.id} had start 2021-04-19, no end."
    )
  end

  it "folds an ended pair whose portal start and end are 1st-of-month placeholders, taking FileMaker's days" do
    portal = facilitator(start_date: Date.new(2020, 10, 1), end_date: Date.new(2026, 2, 1), inactive: true)
    imported = facilitator(start_date: Date.new(2020, 10, 27), end_date: Date.new(2026, 2, 13), inactive: true, filemaker_code: "PS0011")

    result = dedupe

    expect(Affiliation.exists?(imported.id)).to be(false)
    expect(portal.reload).to have_attributes(start_date: Date.new(2020, 10, 27), end_date: Date.new(2026, 2, 13), filemaker_code: "PS0011")
    expect(portal.comments.pluck(:body)).to include(
      "FileMaker Personnel PS0011 folded into this affiliation; its start moved from 2020-10-01 to FileMaker's 2020-10-27 " \
      "and its end moved from 2026-02-01 to FileMaker's 2026-02-13. " \
      "The folded affiliation ##{imported.id} had start 2020-10-27, end 2026-02-13, inactive."
    )
    expect(result.results[:merged].size).to eq(1)
  end

  it "keeps an ended pair apart when the portal end on the 1st is in another month" do
    portal = facilitator(start_date: Date.new(2020, 10, 1), end_date: Date.new(2026, 3, 1), inactive: true)
    imported = facilitator(start_date: Date.new(2020, 10, 27), end_date: Date.new(2026, 2, 13), inactive: true, filemaker_code: "PS0012")

    result = dedupe

    expect(Affiliation.exists?(imported.id)).to be(true)
    expect(portal.reload.end_date).to eq(Date.new(2026, 3, 1))
    expect(result.results[:merged]).to be_empty
  end

  it "names every value the folded row held in the merge comment" do
    portal = facilitator(start_date: nil, end_date: Date.new(2018, 6, 30), inactive: true)
    address = create(:address, addressable: organization, street_address: "12 Main St")
    imported = facilitator(start_date: Date.new(2015, 2, 2), end_date: Date.new(2018, 6, 30), inactive: true,
                           filemaker_code: "PS0010", organization_address: address, primary_contact: true)

    dedupe

    expect(portal.comments.pluck(:body)).to include(
      "FileMaker Personnel PS0010 folded into this affiliation; it keeps its own dates. " \
      "The folded affiliation ##{imported.id} had start 2015-02-02, end 2018-06-30, " \
      "address #{address.name.squish} (address ##{address.id}), primary contact, inactive."
    )
  end

  it "writes nothing on a dry run" do
    facilitator(start_date: Date.new(2015, 3, 20), end_date: nil)
    imported = facilitator(start_date: Date.new(2015, 3, 1), end_date: nil, filemaker_code: "PS0001")

    expect(described_class.new(dry_run: true).call.results[:merged].size).to eq(1)
    expect(Affiliation.exists?(imported.id)).to be(true)
  end

  it "fills a portal row's blank dates from the imported one" do
    portal = facilitator(start_date: nil, end_date: nil)
    facilitator(start_date: Date.new(2012, 5, 1), end_date: nil, filemaker_code: "PS0002")

    dedupe

    expect(portal.reload).to have_attributes(start_date: Date.new(2012, 5, 1), filemaker_code: "PS0002")
  end

  it "fills a portal row's blank address from the imported one" do
    portal = facilitator(start_date: Date.new(2012, 6, 1), end_date: nil)
    address = create(:address, addressable: organization)
    facilitator(start_date: Date.new(2012, 5, 1), end_date: nil, filemaker_code: "PS0007", organization_address: address)

    dedupe

    expect(portal.reload.organization_address).to eq(address)
  end

  it "keeps a different stretch apart" do
    facilitator(start_date: Date.new(2024, 1, 10), end_date: nil)
    facilitator(start_date: Date.new(2010, 2, 1), end_date: Date.new(2012, 12, 31), inactive: true, filemaker_code: "PS0003")

    expect { dedupe }.not_to change(Affiliation, :count)
  end

  it "lists a pair whose dates agree but whose open and ended states don't" do
    facilitator(start_date: nil, end_date: nil)
    facilitator(start_date: Date.new(2010, 2, 1), end_date: Date.new(2012, 12, 31), inactive: true, filemaker_code: "PS0004")

    result = dedupe

    expect(Affiliation.count).to eq(2)
    expect(result.results[:listed].sole).to include("PS0004", "one is open and the other ended")
  end

  it "leaves two imported rows alone" do
    facilitator(start_date: Date.new(2010, 2, 1), end_date: nil, filemaker_code: "PS0005")
    facilitator(start_date: Date.new(2010, 2, 1), end_date: Date.new(2011, 1, 1), inactive: true, filemaker_code: "PS0006")

    expect(dedupe.results.values.flatten).to be_empty
  end
end
