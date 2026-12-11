require "rails_helper"

RSpec.describe IdeaAssetTransfer do
  let(:idea) { create(:workshop_idea) }
  let(:workshop) { create(:workshop) }

  def transfer(record: workshop, from: idea)
    described_class.new(record: record, idea: from).call
    record.reload
  end

  it "copies every file, making the first gallery file the primary asset" do
    create_list(:gallery_asset, 2, :with_file, owner: idea)

    transfer

    expect(workshop.primary_asset.file).to be_attached
    expect(workshop.gallery_assets.count).to eq(1)
    expect(idea.reload.assets.count).to eq(2)
  end

  it "keeps the primary asset the record already has" do
    primary = create(:primary_asset, :with_file, owner: workshop)
    create(:gallery_asset, :with_file, owner: idea)

    transfer

    expect(workshop.primary_asset).to eq(primary)
    expect(workshop.gallery_assets.count).to eq(1)
  end

  it "does nothing without an idea" do
    expect { transfer(from: nil) }.not_to change(Asset, :count)
  end
end
