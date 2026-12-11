require "rails_helper"

RSpec.describe FundersHelper, type: :helper do
  describe "#recipient_portrait_image" do
    let(:person) { create(:person) }

    it "falls back to an image from one of their stories" do
      plain = create(:story, author: person)
      with_video = create(:story, author: person, youtube_url: "https://www.youtube.com/watch?v=abc123")

      expect(helper.recipient_portrait_image(person, [ plain, with_video ])).to eq("https://i.ytimg.com/vi/abc123/hqdefault.jpg")
    end

    it "is nil when neither they nor their stories have an image" do
      expect(helper.recipient_portrait_image(person, [ create(:story, author: person) ])).to be_nil
    end
  end

  describe "#recipient_affiliation" do
    let(:person) { create(:person) }

    it "prefers their active job over the org they facilitate for" do
      create(:affiliation, :facilitator, person:)
      job = create(:affiliation, person:, title: "Case manager")

      expect(helper.recipient_affiliation(person.reload)).to eq(job)
    end

    it "falls back to the org they facilitate for" do
      facilitator = create(:affiliation, :facilitator, person:)

      expect(helper.recipient_affiliation(person.reload)).to eq(facilitator)
    end
  end
end
