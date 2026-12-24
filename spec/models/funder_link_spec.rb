require "rails_helper"

RSpec.describe FunderLink do
  let(:funder) { create(:organization) }

  it "makes one link per funder, with a slug and a six-character code" do
    link = described_class.for(funder)

    expect(described_class.for(funder)).to eq(link)
    expect(link.slug.length).to be >= 20
    expect(link.access_code).to match(/\A[A-Z2-9]{6}\z/)
  end

  it "matches the code however it's typed" do
    link = described_class.for(funder)

    expect(link.code_matches?(" #{link.access_code.downcase} ")).to be(true)
    expect(link.code_matches?("")).to be(false)
  end
end
