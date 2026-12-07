# People at each facilitator training, split by whether they'd been with us before
# its start date: a Returnee has an earlier registration matching the attendance
# filter, in any year, or an earlier facilitator affiliation (which covers trainings
# from before the portal); everyone else is a First-timer.
class EventAttendeeHistoryReport < EventProgramStatusReport
  STATUS_LABELS = { first_timer: "First-timer", returnee: "Returnee" }.freeze

  Engagement = Data.define(:status)

  module PersonCounts
    def first_timer_count = count_of(:first_timer)
    def returnee_count = count_of(:returnee)
    def person_count = subject_count
    def distinct_person_count = distinct_subject_count
  end

  Column = Class.new(EventProgramStatusReport::Column) { include PersonCounts }
  YearGroup = Class.new(EventProgramStatusReport::YearGroup) { include PersonCounts }

  include PersonCounts

  private

  def subject_class = Person

  def subject_ids_by_event
    pairs_by_event(EventRegistration.merge(registrations), :registrant_id)
  end

  def classify(person, event)
    facilitation = FacilitatorProgramStatus.for(person, as_of: event.starts_on)
    returning = facilitation.status != :new || registered_before?(person, facilitation.as_of)
    Engagement.new(status: returning ? :returnee : :first_timer)
  end

  def registered_before?(person, date)
    first_registered_on[person.id]&.before?(date)
  end

  def first_registered_on
    @first_registered_on ||= registrations
      .joins(:event)
      .where(registrant_id: subject_links.values.flatten.uniq)
      .where.not(events: { start_date: nil })
      .group(:registrant_id)
      .minimum("events.start_date")
      .transform_values { |start| start.in_time_zone(Event::PROGRAM_ZONE).to_date }
  end
end
