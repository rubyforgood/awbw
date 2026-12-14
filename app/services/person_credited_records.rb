# The authored records a person is credited on, as both the combined feed
# (PersonCommentAggregator) and the "Log it against" picker
# (PeopleHelper#person_record_targets) count them — so a note filed against one
# always shows in the feed. Most follow full author-credit semantics (explicit
# author, else the creating account's person, via AuthorCreditable#credited_to_person);
# stories match only their author or co-author; story ideas name no author, so only
# the creating account's person counts.
# The differing scopes are named here once so the two call sites can't drift.
module PersonCreditedRecords
  module_function

  def stories(person)
    Story.by_author_or_co_author(person.id)
  end

  def story_ideas(person)
    StoryIdea.created_by_person(person&.id)
  end

  def workshop_monthly_reports(person)
    WorkshopMonthlyReport.credited_to_person(person)
  end

  def workshop_ideas(person)
    WorkshopIdea.credited_to_person(person)
  end

  def workshop_logs(person)
    WorkshopLog.credited_to_person(person)
  end

  def workshop_variations(person)
    WorkshopVariation.credited_to_person(person)
  end

  def workshop_variation_ideas(person)
    WorkshopVariationIdea.credited_to_person(person)
  end
end
