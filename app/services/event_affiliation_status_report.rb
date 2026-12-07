# People at each facilitator training, split by their own facilitator history on
# its start date: First-timer (none before), Refresher (one still active) or
# Returnee (all had ended). The person-level twin of EventProgramStatusReport —
# same rule, judged on the person's affiliations at any organization.
class EventAffiliationStatusReport < EventProgramStatusReport
  STATUS_LABELS = { new: "First-timer", ongoing: "Refresher", reinstated: "Returnee" }.freeze

  module PersonCounts
    def person_count = organization_count
    def distinct_person_count = distinct_organization_count
  end

  YearGroup = Struct.new(:year, :columns, :in_progress, keyword_init: true) do
    include Aggregates
    include PersonCounts
  end

  include PersonCounts

  private

  def subject_class = Person

  def subject_ids_by_event
    pairs_by_event(EventRegistration.merge(registrations), :registrant_id)
  end
end
