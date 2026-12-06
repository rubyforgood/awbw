require "rails_helper"

RSpec.describe ApplicationRecord do
  describe ".matches_first" do
    let!(:body_match) { create(:story, title: "Newest story", rhino_body: "<p>about quilting</p>") }
    let!(:title_match) { create(:story, title: "A quilting circle", created_at: 1.month.ago) }
    let!(:exact_match) { create(:story, title: "Quilting", created_at: 1.year.ago) }
    let(:stories) { Story.where(id: [ body_match, title_match, exact_match ]).order(created_at: :desc) }

    it "leads with the exact match, then title matches, then the existing order" do
      expect(stories.matches_first(:title, " quilting ").to_a).to eq([ exact_match, title_match, body_match ])
    end

    it "keeps the existing order when the query is blank" do
      expect(stories.matches_first(:title, "").to_a).to eq([ body_match, title_match, exact_match ])
    end

    it "treats LIKE wildcards in the query literally" do
      expect(stories.matches_first(:title, "%").to_a).to eq([ body_match, title_match, exact_match ])
    end
  end
end
