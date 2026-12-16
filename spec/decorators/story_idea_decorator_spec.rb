require "rails_helper"

RSpec.describe StoryIdeaDecorator do
  describe "#story_by_people" do
    it "lists the author and co-author rather than the submitter" do
      author = create(:person)
      co_author = create(:person)
      story_idea = create(:story_idea, created_by: create(:user, :with_person), author:, co_author:)

      expect(story_idea.decorate.story_by_people).to eq([ author, co_author ])
    end

    it "falls back to the submitter's person when no author is named" do
      submitter = create(:user, :with_person)
      story_idea = create(:story_idea, created_by: submitter, author: nil)

      expect(story_idea.decorate.story_by_people).to eq([ submitter.person ])
    end
  end
end
