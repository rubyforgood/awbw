class StoryIdeaDecorator < ApplicationDecorator
  include ::StoryReferenceLinks

  def page_title_label
    object.title
  end

  def title
    name
  end

  def story_by_people
    [ author_person, co_author ].compact.uniq
  end

  def detail(length: 100)
    text = rhino_body&.to_plain_text
    length ? text&.truncate(length) : text
  end

  private

  def workshop_references
    story_idea_workshops
  end
end
