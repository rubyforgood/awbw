require "rails_helper"

RSpec.describe GrantShowcase do
  let(:grant) { create(:grant) }
  let(:person) { create(:person) }

  subject(:showcase) { described_class.new(grant) }

  describe "#recipients" do
    it "lists each person once, even with several awards" do
      create(:scholarship, grant: grant, recipient: person)
      create(:scholarship, grant: grant, recipient: person)

      expect(showcase.recipients).to eq([ person ])
      expect(showcase.scholarships_for(person).size).to eq(2)
    end

    it "leaves out declined awards" do
      create(:scholarship, grant: grant, recipient: person, agreement_response_status: "declined")

      expect(showcase.recipients).to be_empty
    end
  end

  describe "#stories_for" do
    let!(:scholarship) { create(:scholarship, grant: grant, recipient: person) }

    it "includes published stories written since the award, funder-only ones too" do
      published = create(:story, :published, author: person)
      funder_only = create(:story, :published, author: person, funder_only: true)
      co_authored = create(:story, :published, author: create(:person), co_author: person)

      expect(showcase.stories_for(person)).to contain_exactly(published, funder_only, co_authored)
    end

    it "leaves out drafts, funder-only ones too, and stories from before the award" do
      create(:story, :unpublished, author: person)
      create(:story, :unpublished, author: person, funder_only: true)
      create(:story, :published, author: person, created_at: scholarship.created_at - 2.days)

      expect(showcase.stories_for(person)).to be_empty
    end
  end

  describe "#funded_cents" do
    it "adds every period, or just the chosen one" do
      latest = grant.grant_periods.first
      earlier = create(:grant_period, grant: grant, amount_cents: 200_000, starts_on: Date.new(2020, 1, 1))

      expect(described_class.new(grant.reload).funded_cents).to eq(latest.amount_cents + 200_000)
      expect(described_class.new(grant, period: earlier).funded_cents).to eq(200_000)
    end
  end
end
