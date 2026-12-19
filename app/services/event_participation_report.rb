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
# The status detail (attended, partial/1-day, no-show, etc.) is a per-status
# registration count. A partial attendance, no-show or cancellation that then
# transferred out counts under both that outcome and "Transferred out"; the totals,
# the "other" bucket and the chart's outcome column count it once.
class EventParticipationReport
  # Registration outcomes in display order — left to right across the per-event
  # detail row (attended first, then the rest of the attendance detail).
  STATUS_LABELS = {
    "attended" => "Attended",
    "registered" => "Registered",
    "transferred_in" => "Transferred in",
    "cancelled" => "Cancelled",
    "incomplete_attendance" => "Partial (1-day)",
    "no_show" => "No show",
    "transferred_out" => "Transferred out"
  }.freeze
  # Transferred in is a link, not a status: those registrations already count under the status they hold here.
  STATUSES = (STATUS_LABELS.keys - [ EventRegistration::TRANSFERRED_IN_FILTER ]).freeze
  # The chart's outcome column stacks each registration once, so a transfer out sits under the outcome it
  # followed; "transferred_out" here is the ones with no PRE_TRANSFER_OUTCOMES status.
  CHART_LABELS = {
    "attended" => "Attended",
    "registered" => "Registered (unresolved)",
    "transferred_out" => "Registered (transferred)",
    "cancelled" => "Cancelled, incl. transfers",
    "incomplete_attendance" => "Partial (1-day), incl. transfers",
    "no_show" => "No show, incl. transfers"
  }.freeze
  # Full counts, stacked in their own column beside the outcomes because they overlap them.
  CHART_TRANSFER_LABELS = { "transferred_in" => "All transfers in", "transferred_out" => "All transfers out" }.freeze
  # One per chart series, in the attendance badges' hues (EventRegistrationDecorator::ATTENDANCE_STATUS_CLASSES).
  CHART_COLORS = %w[#16a34a #93c5fd #d8b4fe #d1d5db #d97706 #dc2626 #0d9488 #7e22ce].freeze
  # The outcomes with no headline card/column of their own (registered, transfers,
  # cancellations). With attended, partial and no-show they total the registration
  # count, so the four buckets read across to Total registrations. Matches the
  # registrants index "other" attendance filter.
  OTHER_STATUSES = (STATUSES - EventRegistration::NAMED_OUTCOME_STATUSES).freeze

  # Per-event outcome counts. Unique people equals attended seats here: the
  # [registrant_id, event_id] uniqueness index means a person holds one
  # registration per event, so people and seats only diverge once aggregated
  # across events (a year subtotal or the grand total).
  Row = Struct.new(:event, :status_counts, :pre_transfer_counts, :transferred_in_count, keyword_init: true) do
    def year
      event.start_date&.year
    end

    def count_for(status)
      return transferred_in_count if status == EventRegistration::TRANSFERRED_IN_FILTER

      status_counts.fetch(status, 0) + pre_transfer_counts.fetch(status, 0)
    end

    # Each registration under one status only, for figures that stack to the total.
    def exclusive_count_for(status)
      status == "transferred_out" ? count_for(status) - pre_transfer_counts.values.sum : count_for(status)
    end

    def attended_seats
      count_for("attended")
    end
    alias_method :unique_people, :attended_seats

    def total_registrations
      STATUSES.sum { |status| exclusive_count_for(status) }
    end

    # Registrations still in play (registered / attended / partial / transferred
    # in) vs those that fell away (cancelled / no-show / transferred out) — the
    # headline counts active, with inactive shown alongside in parentheses.
    def active_registration_count
      EventRegistration::ACTIVE_STATUSES.sum { |status| status_counts.fetch(status, 0) }
    end

    def inactive_registration_count
      EventRegistration::INACTIVE_STATUSES.sum { |status| status_counts.fetch(status, 0) }
    end

    def count_other
      OTHER_STATUSES.sum { |status| exclusive_count_for(status) }
    end
  end

  # Additive figures — seats and per-status counts — so a year subtotal or the
  # grand total is a plain sum over rows. Unique people is deliberately NOT here:
  # people don't add across events, so each level computes its own distinct count.
  module Aggregates
    def attended_seats
      rows.sum(&:attended_seats)
    end

    def count_for(status)
      rows.sum { |row| row.count_for(status) }
    end

    def exclusive_count_for(status)
      rows.sum { |row| row.exclusive_count_for(status) }
    end

    def total_registrations
      rows.sum(&:total_registrations)
    end

    def active_registration_count
      rows.sum(&:active_registration_count)
    end

    def inactive_registration_count
      rows.sum(&:inactive_registration_count)
    end

    def count_other
      rows.sum(&:count_other)
    end
  end

  # One calendar year of events, with its rows, additive subtotals, and its own
  # distinct-people count (passed in — it can't be summed from the rows).
  YearGroup = Struct.new(:year, :rows, :unique_people, :in_progress, keyword_init: true) do
    include Aggregates
  end

  include Aggregates
  include ReportPeriods

  # [ [ group, [ [ label, color ], … ] ], … ] for the chart's key, in chart_series order.
  # A starred outcome includes people who then transferred out.
  def self.chart_key
    outcome_labels = CHART_LABELS.map do |status, label|
      status.in?(EventRegistration::PRE_TRANSFER_OUTCOMES) ? "#{STATUS_LABELS[status]}*" : label
    end
    [ [ "Outcomes", outcome_labels.zip(CHART_COLORS) ],
      [ "Transfers", %w[In Out].zip(CHART_COLORS.last(CHART_TRANSFER_LABELS.size)) ] ]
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
      Row.new(event: event, status_counts: status_counts_by_event.fetch(event.id, {}),
              pre_transfer_counts: pre_transfer_counts_by_event.fetch(event.id, {}),
              transferred_in_count: transferred_in_counts_by_event.fetch(event.id, 0))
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

  # Column series by year, oldest to newest: every registration status (seats, one
  # consistent unit) stacked so the column totals to all registrations, then
  # transfers in and out in a second column beside it.
  def chart_series
    outcomes = CHART_LABELS.map do |status, label|
      { name: label, stack: "outcomes", data: chart_points { |group| group.exclusive_count_for(status) } }
    end
    transfers = CHART_TRANSFER_LABELS.map do |status, label|
      { name: label, stack: "transfers", data: chart_points { |group| group.count_for(status) } }
    end
    outcomes + transfers
  end

  private

  def chart_points
    years.select(&:year).reverse.map { |group| [ group.year.to_s, yield(group) ] }
  end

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

  # { event_id => { status => count } } from one grouped query, so no per-event
  # round trip and no Ruby readiness pass.
  def status_counts_by_event
    @status_counts_by_event ||= EventRegistration.status_counts_by_event(event_ids)
  end

  def transferred_in_counts_by_event
    @transferred_in_counts_by_event ||= EventRegistration.transferred_in.where(event_id: event_ids).group(:event_id).count
  end

  def pre_transfer_counts_by_event
    @pre_transfer_counts_by_event ||= EventRegistration.pre_transfer_outcome_counts_by_event(event_ids)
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
