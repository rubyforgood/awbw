require "rails_helper"

RSpec.describe AffiliationServices::DedupeImportedPeopleToOrgs do
  let!(:person) { create(:person) }
  let!(:organization) { create(:organization) }

  before do
    %w[67001 67002].each { |fm_id| FmPeopleToOrganization.create!(fm_id:, data: {}) }
  end

  after { Current.reset }

  def job(**attributes)
    create(:affiliation, person:, organization:, type: "job", start_date: nil, end_date: nil, **attributes)
  end

  def dedupe
    described_class.new.call
  end

  it "folds an imported job into the portal one with its title, keeping the portal's dates" do
    portal = job(title: "Case Manager", start_date: Date.new(2024, 2, 1))
    imported = job(title: "case manager", filemaker_code: "67001")
    imported.comments.create!(topic: "FileMaker import", body: "FileMaker people-to-organizations 67001 at ORG00001: title case manager.")

    result = dedupe

    expect(Affiliation.exists?(imported.id)).to be(false)
    expect(portal.reload).to have_attributes(title: "Case Manager", start_date: Date.new(2024, 2, 1), filemaker_code: "67001")
    expect(portal.comments.pluck(:body)).to include(
      "FileMaker people-to-organizations 67001 at ORG00001: title case manager.",
      "FileMaker people-to-organizations 67001 folded into this affiliation; it keeps its own dates. " \
      "The folded affiliation ##{imported.id} had no start, no end, title case manager."
    )
    expect(result.results[:merged].size).to eq(1)
  end

  it "folds an untitled imported job into a titled portal one for the same stretch, keeping its title" do
    portal = job(title: "Therapist", start_date: Date.new(2024, 2, 1))
    imported = job(title: nil, filemaker_code: "67001")

    result = dedupe

    expect(Affiliation.exists?(imported.id)).to be(false)
    expect(portal.reload).to have_attributes(title: "Therapist", filemaker_code: "67001")
    expect(result.results[:merged].size).to eq(1)
  end

  it "keeps an untitled imported job apart from a titled one over a different stretch" do
    job(title: "Therapist", start_date: Date.new(2024, 2, 1))
    job(title: nil, end_date: Date.new(2023, 5, 10), inactive: true, filemaker_code: "67001")

    expect { dedupe }.not_to change(Affiliation, :count)
  end

  it "keeps a job with another title apart" do
    job(title: "Therapist")
    job(title: "Advocate", filemaker_code: "67001")

    expect { dedupe }.not_to change(Affiliation, :count)
  end

  it "lists a pair the portal shows open and FileMaker shows ended" do
    job(title: "Advocate")
    job(title: "Advocate", end_date: Date.new(2023, 5, 10), inactive: true, filemaker_code: "67002")

    result = dedupe

    expect(Affiliation.count).to eq(2)
    expect(result.results[:listed].sole).to include("67002", "one is open and the other ended")
  end

  it "leaves Facilitator affiliations to the Personnel dedupe" do
    create(:affiliation, person:, organization:, type: "facilitator", start_date: nil, end_date: nil)
    job(title: nil, filemaker_code: "67001")

    expect(dedupe.results.values.flatten).to be_empty
  end
end
