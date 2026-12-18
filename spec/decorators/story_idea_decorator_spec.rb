require "rails_helper"

RSpec.describe StoryIdeaDecorator do
  describe "#authors" do
    it "lists the author and co-author rather than the submitter" do
      author = create(:person)
      co_author = create(:person)
      story_idea = create(:story_idea, created_by: create(:user, :with_person), author:, co_author:)

      expect(story_idea.decorate.authors).to eq([ author, co_author ])
    end

    it "is empty when no author is named, even with a submitter" do
      story_idea = create(:story_idea, created_by: create(:user, :with_person), author: nil)

      expect(story_idea.decorate.authors).to be_empty
    end
  end
end
