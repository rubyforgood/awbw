# People at each event, split by whether they'd attended an AWBW event before its start
# date (any year): First-timer or Returnee. A second split asks the same of trainings
# alone: a Returning trainee had attended a facilitator training before. A facilitator
# affiliation started before the date counts as a past training, which covers trainings
# from before the portal. The attendance filter picks who is counted at each event; past
# attendance always means attended.
class EventAttendeeHistoryReport < EventProgramStatusReport
  CHART_LABELS = { first_timer: "First-timer", returnee: "Returnee" }.freeze

  # :first_timer, :returning_other_events or :returning_trainee — training history
  # implies event history, so three statuses cover both splits.
  Engagement = Data.define(:status)

  module PersonCounts
    def first_timer_count = count_of(:first_timer)
    def returnee_count = count_of(:returning_other_events) + count_of(:returning_trainee)
    def new_trainee_count = count_of(:first_timer) + count_of(:returning_other_events)
    def returning_trainee_count = count_of(:returning_trainee)
    def person_count = subject_count
    def distinct_person_count = distinct_subject_count
  end

  Column = Class.new(EventProgramStatusReport::Column) { include PersonCounts }
  YearGroup = Class.new(EventProgramStatusReport::YearGroup) { include PersonCounts }

  include PersonCounts

  def chart_series
    ascending = years.reject { |group| group.year.nil? }.reverse
    CHART_LABELS.map do |key, name|
      { name: name, data: ascending.map { |group| [ group.year.to_s, group.public_send(:"#{key}_count") ] } }
    end
  end

  private

  def subject_class = Person

  def subject_ids_by_event
    pairs_by_event(EventRegistration.merge(registrations), :registrant_id)
  end

  def classify(person, event)
    facilitation = FacilitatorProgramStatus.for(person, as_of: event.starts_on)
    anchor = facilitation.as_of
    status = if facilitation.status != :new || attended_before?(person, anchor, training: true)
      :returning_trainee
    elsif attended_before?(person, anchor, training: false)
      :returning_other_events
    else
      :first_timer
    end
    Engagement.new(status: status)
  end

  def attended_before?(person, date, training:)
    first_attended_on[[ person.id, training ]]&.before?(date)
  end

  # { [person id, facilitator training?] => earliest attended event date }.
  def first_attended_on
    @first_attended_on ||= EventRegistration.attended
      .joins(:event)
      .where(registrant_id: subject_links.values.flatten.uniq)
      .where.not(events: { start_date: nil })
      .group(:registrant_id, "events.facilitator_training")
      .minimum("events.start_date")
      .transform_values { |start| start.in_time_zone(Event::PROGRAM_ZONE).to_date }
  end
end
