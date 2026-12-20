# Participation report: how many people completed each training, grouped by
# calendar year for an over-time view and annual-report figures. The sibling of
# EventRevenueReport — same year-grouped shape, but counting people instead of
# dollars.
#
# "Completed" = fully attended (EventRegistration status "attended"). The
# headline is UNIQUE PEOPLE (distinct registrants), because a person who attends
# two trainings in a year is one person we trained, not two. Seats (attended
# registration count) are additive and shown alongside when they differ, which
# is exactly where repeat attendees show up.
#
# Every registration has one outcome (attended, partial, no-show, etc.), so the
# outcomes add up to total registrations. Transfers out and in are counted apart, in
# total and within each outcome: someone who transferred out keeps the outcome they had here.
class EventParticipationReport
  # The attendance badges' hues (EventRegistrationDecorator::ATTENDANCE_STATUS_CLASSES).
  OUTCOME_COLORS = {
    "attended" => "#16a34a",
    "incomplete_attendance" => "#d97706",
    "no_show" => "#dc2626",
    "cancelled" => "#d1d5db",
    "registered" => "#93c5fd"
  }.freeze

  # Per-event outcome counts. Unique people equals attended seats here: the
  # [registrant_id, event_id] uniqueness index means a person holds one
  # registration per event, so people and seats only diverge once aggregated
  # across events (a year subtotal or the grand total).
  Row = Struct.new(:event, :outcome_counts, :transferred_out_counts, :transferred_in_counts, :unreconciled_counts, keyword_init: true) do
    def year
      event.start_date&.year
    end

    # An outcome or a transfer direction, matching the .attendance_status filter.
    def count_for(filter)
      case filter
      when "transferred_out" then transferred_out_counts.values.sum
      when EventRegistration::TRANSFERRED_IN_FILTER then transferred_in_counts.values.sum
      else outcome_counts.fetch(filter, 0)
      end
    end

    def transferred_out_count_for(outcome)
      transferred_out_counts.fetch(outcome, 0)
    end

    def unreconciled_count_for(outcome)
      unreconciled_counts.fetch(outcome, 0)
    end

    def transferred_in_count_for(outcome)
      transferred_in_counts.fetch(outcome, 0)
    end

    def attended_seats
      count_for("attended")
    end
    alias_method :unique_people, :attended_seats

    def total_registrations
      outcome_counts.values.sum
    end
  end

  # Additive figures — seats and per-outcome counts — so a year subtotal or the
  # grand total is a plain sum over rows. Unique people is deliberately NOT here:
  # people don't add across events, so each level computes its own distinct count.
  module Aggregates
    def attended_seats
      rows.sum(&:attended_seats)
    end

    def count_for(status)
      rows.sum { |row| row.count_for(status) }
    end

    def unreconciled_count_for(outcome)
      rows.sum { |row| row.unreconciled_count_for(outcome) }
    end

    def transferred_out_count_for(outcome)
      rows.sum { |row| row.transferred_out_count_for(outcome) }
    end

    def transferred_in_count_for(outcome)
      rows.sum { |row| row.transferred_in_count_for(outcome) }
    end

    def total_registrations
      rows.sum(&:total_registrations)
    end
  end

  # One calendar year of events, with its rows, additive subtotals, and its own
  # distinct-people count (passed in — it can't be summed from the rows).
  YearGroup = Struct.new(:year, :rows, :unique_people, :in_progress, keyword_init: true) do
    include Aggregates
  end

  include Aggregates
  include ReportPeriods

  # [ [ label, color ], … ] for the chart's key.
  def self.chart_key
    EventRegistration::OUTCOME_LABELS.map { |outcome, label| [ label, OUTCOME_COLORS.fetch(outcome) ] }
  end

  def initialize(events, current_year: Date.current.year, featured_year: nil)
    @events = events.to_a
    @current_year = current_year
    # nil means no specific year is featured (all-time): the headline aggregates
    # every event rather than collapsing to the current year.
    @featured_year_value = featured_year
  end

  def rows
    @rows ||= @events.map do |event|
      Row.new(event: event, outcome_counts: outcome_counts_by_event.fetch(event.id, {}),
              transferred_out_counts: transferred_out_counts_by_event.fetch(event.id, {}),
              transferred_in_counts: transferred_in_counts_by_event.fetch(event.id, {}),
              unreconciled_counts: unreconciled_counts_by_event.fetch(event.id, {}))
    end
  end

  def any?
    rows.any?
  end

  # Calendar-year groups, newest first, each with a subtotal. Events without a
  # start date fall under a nil year that sorts last.
  def years
    @years ||= rows
      .group_by(&:year)
      .map do |year, year_rows|
        YearGroup.new(
          year: year,
          rows: year_rows,
          unique_people: unique_people_by_year.fetch(year, 0),
          in_progress: year == @current_year
        )
      end
      .sort_by { |group| [ group.year ? 0 : 1, -(group.year || 0) ] }
  end

  # Distinct people who attended across every event in scope. Its own query, not
  # a sum of the year subtotals, because people aren't additive across years.
  def unique_people
    @unique_people ||= EventRegistration.attended.where(event_id: event_ids).distinct.count(:registrant_id)
  end

  # The group whose figures lead the KPI strip: the filtered/navigated-from year,
  # falling back to the most recent year present. When no year is featured
  # (all-time), an aggregate of every event so the headline isn't year-scoped.
  def featured_year
    return all_events_group if @featured_year_value.nil?
    years_by_value[@featured_year_value] || years.first
  end

  # A single group spanning every event, under a nil year so the headline reads
  # "All events". unique_people is the distinct all-scope count (not a sum of
  # year subtotals). Used as the all-time headline.
  def all_events_group
    @all_events_group ||= YearGroup.new(year: nil, rows: rows, unique_people: unique_people, in_progress: false)
  end

  # The most recent year-group strictly older than the featured one, for a
  # year-over-year delta. Nil when there's nothing older to compare against.
  def prior_year
    return nil unless featured_year&.year
    years.find { |group| group.year && group.year < featured_year.year }
  end

  # The reach of the scoped registrants with the given attendance outcome: how many
  # distinct organizations, sectors, states, countries and cities they span, for a
  # given calendar year (nil = every year in scope). Read "via registrants", like the event
  # dashboard's breakdown cards. States, countries, and cities are where each
  # registrant is today (PersonLocations — work, else home).
  Demographics = Struct.new(:organizations, :sectors, :states, :countries, :cities, keyword_init: true)

  def demographics(year: nil, attendance_status: EventProgramStatusReport::DEFAULT_ATTENDANCE_STATUS)
    registrations = outcome_registrations(year, attendance_status)
    person_ids = registrations.distinct.pluck(:registrant_id)
    organization_ids = EventRegistrationOrganization
      .where(event_registration_id: registrations.select(:id))
      .distinct
      .pluck(:organization_id)
    locations = PersonLocations.new(person_ids)
    Demographics.new(
      organizations: organization_ids.size,
      sectors: SectorableItem.where(sectorable_type: "Person", sectorable_id: person_ids).distinct.count(:sector_id),
      states: locations.registrant_ids_by(:state).size,
      countries: locations.registrant_ids_by(:country).size,
      cities: locations.registrant_ids_by(:city).size
    )
  end

  # Registrations and distinct people with the given attendance outcome, each split by
  # whether the event is a facilitator training, for a calendar year (nil = every year in
  # scope). Someone at both a training and another event counts on each side, so the
  # people splits can sum to more than the total.
  Outcome = Struct.new(:registrations, :people, :person_ids, :inactive_registrations, keyword_init: true)

  def outcome(year: nil, attendance_status: EventProgramStatusReport::DEFAULT_ATTENDANCE_STATUS)
    tally(outcome_registrations(year, attendance_status))
  end

  # The same tally over active registrations (registered / attended / partial), with
  # the inactive ones counted alongside — the Active registrations headline.
  def active_outcome(year: nil)
    tally(in_year(EventRegistration.active.where(event_id: event_ids), year),
          inactive: in_year(EventRegistration.inactive.where(event_id: event_ids), year).count)
  end

  # Stacked-column series by year, oldest to newest — every outcome
  # (seats, one consistent unit) so the bar totals to all registrations and the
  # hover shows the full outcome breakdown, in OUTCOME_LABELS order.
  def chart_series
    ascending = years.reject { |group| group.year.nil? }.reverse
    EventRegistration::OUTCOME_LABELS.map do |outcome, label|
      { name: label, data: ascending.map { |group| [ group.year.to_s, group.count_for(outcome) ] } }
    end
  end

  private

  # A zeroed year group for a period with no events, so the summary card renders
  # 0 rather than blank.
  def empty_year_group(year)
    YearGroup.new(year: year, rows: [], unique_people: 0, in_progress: false)
  end

  def tally(registrations, inactive: registrations.inactive.count)
    scope = registrations.joins(:event)
    by_kind = scope.group("events.facilitator_training")
    registration_counts = by_kind.count
    people_counts = by_kind.distinct.count(:registrant_id)
    person_ids = scope.distinct.pluck(:registrant_id)
    Outcome.new(
      registrations: { total: registration_counts.values.sum, trainings: registration_counts[true].to_i, non_trainings: registration_counts[false].to_i },
      people: { total: person_ids.size, trainings: people_counts[true].to_i, non_trainings: people_counts[false].to_i },
      person_ids: person_ids,
      inactive_registrations: inactive
    )
  end

  def outcome_registrations(year, attendance_status)
    scope = in_year(EventRegistration.where(event_id: event_ids), year)
    return scope if attendance_status == EventRegistration::FILTER_ALL
    scope.attendance_status(attendance_status)
  end

  def in_year(scope, year)
    return scope unless year
    scope.joins(:event).where("YEAR(events.start_date) = ?", year)
  end

  def event_ids
    @event_ids ||= @events.map(&:id)
  end

  def years_by_value
    @years_by_value ||= years.index_by(&:year)
  end

  # { event_id => { outcome => count } } from one grouped query, so no per-event
  # round trip and no Ruby readiness pass.
  def outcome_counts_by_event
    @outcome_counts_by_event ||= EventRegistration.outcome_counts_by_event(event_ids)
  end

  def transferred_out_counts_by_event
    @transferred_out_counts_by_event ||= EventRegistration.where(status: "transferred_out").outcome_counts_by_event(event_ids)
  end

  # { event_id => { outcome => count } } of people at an ended event whose outcome still needs
  # recording: still registered, or partial without a transfer in or out.
  def unreconciled_counts_by_event
    @unreconciled_counts_by_event ||= begin
      ended = EventRegistration.where(event_id: @events.select(&:ended?).map(&:id))
      ended.where(status: "registered")
        .or(ended.where(status: "incomplete_attendance").not_transferred_in)
        .group(:event_id, :status)
        .count
        .each_with_object({}) { |((event_id, status), count), map| (map[event_id] ||= {})[status] = count }
    end
  end

  def transferred_in_counts_by_event
    @transferred_in_counts_by_event ||= EventRegistration.transferred_in.outcome_counts_by_event(event_ids)
  end

  # { year => distinct attended people } in one grouped distinct query. A nil
  # start date extracts to a nil year, matching the "Undated" row group.
  def unique_people_by_year
    @unique_people_by_year ||= EventRegistration.attended
      .joins(:event)
      .where(event_id: event_ids)
      .group(Arel.sql("YEAR(events.start_date)"))
      .distinct
      .count(:registrant_id)
      .transform_keys { |year| year&.to_i }
  end
end
