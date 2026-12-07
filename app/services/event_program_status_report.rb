# Organizations by program status at each facilitator training, grouped by calendar
# year — the figures behind annual reporting. Sibling of EventRevenueReport /
# EventParticipationReport / EventScholarshipReport. Takes decorated events.
#
# Counted two ways, because they answer different questions (ADR-0001 D9):
# the row and year totals count an org once PER training, while
# #distinct_status_counts counts it once for the period, at its earliest training.
class EventProgramStatusReport
  STATUS_LABELS = { new: "New", ongoing: "Ongoing", reinstated: "Reinstated" }.freeze

  # The org-named figures the program-status views read.
  module OrganizationCounts
    def new_count = count_of(:new)
    def ongoing_count = count_of(:ongoing)
    def reinstated_count = count_of(:reinstated)
    def organization_count = subject_count
  end

  # One training's organizations and their statuses, keyed by organization id.
  Column = Struct.new(:event, :statuses, keyword_init: true) do
    include OrganizationCounts

    def subject_count = statuses.size

    def label = event.compact_label
    def date_label = event.start_date? ? event.short_date_range : nil
    def year = event.start_date&.year
    def anchor_date = event.starts_on

    def count_of(status) = statuses.count { |_id, program_status| program_status.status == status }
  end

  # Summed across a year's columns for its totals, and across every column for the
  # all-time total; the distinct figures count each subject once, at its earliest training.
  module Aggregates
    include OrganizationCounts

    def count_of(status) = columns.sum { |column| column.count_of(status) }
    def subject_count = columns.sum(&:subject_count)

    def distinct_count_of(status) = distinct_status_counts.fetch(status, 0)
    def distinct_subject_count = first_status_by_subject.size

    def distinct_organization_count = distinct_subject_count
    def distinct_new_count = distinct_count_of(:new)
    def distinct_ongoing_count = distinct_count_of(:ongoing)
    def distinct_reinstated_count = distinct_count_of(:reinstated)

    # The two ways of adding up disagree, which is when the view needs to say so.
    def repeat_organizations? = organization_count != distinct_organization_count

    private

    def distinct_status_counts
      @distinct_status_counts ||= first_status_by_subject.values.map(&:status).tally
    end

    def first_status_by_subject
      @first_status_by_subject ||= chronological_columns.each_with_object({}) do |column, statuses|
        column.statuses.each { |subject_id, status| statuses[subject_id] ||= status }
      end
    end

    def chronological_columns
      columns.sort_by { |column| column.event.start_date || Time.zone.at(0) }
    end
  end

  # One calendar year of trainings, with its columns and totals.
  YearGroup = Struct.new(:year, :columns, :in_progress, keyword_init: true) do
    include Aggregates
  end

  include Aggregates
  include ReportPeriods

  DEFAULT_ATTENDANCE_STATUS = "attended".freeze

  def initialize(events, current_year: Date.current.year, featured_year: nil, attendance_status: DEFAULT_ATTENDANCE_STATUS)
    @events = events.to_a
    @attendance_status = attendance_status
    @current_year = current_year
    # nil means no specific year is featured (all-time): the headline aggregates
    # every training rather than collapsing to the current year.
    @featured_year_value = featured_year
  end

  # Loads every training's links, then those records with their affiliations, and
  # classifies in memory — a fixed number of queries however many trainings.
  def columns
    @columns ||= begin
      links = subject_links
      subjects = subject_class.where(id: links.values.flatten.uniq).includes(:affiliations).index_by(&:id)
      @events.map do |event|
        statuses = (links[event.id] || []).to_h do |subject_id|
          [ subject_id, classify(subjects.fetch(subject_id), event) ]
        end
        self.class::Column.new(event: event, statuses: statuses)
      end
    end
  end

  def any? = columns.any?

  # Newest year first; undated trainings fall under a nil year that sorts last.
  def years
    @years ||= columns
      .group_by(&:year)
      .map { |year, year_columns| self.class::YearGroup.new(year: year, columns: sorted(year_columns), in_progress: year == @current_year) }
      .sort_by { |group| [ group.year ? 0 : 1, -(group.year || 0) ] }
  end

  # The filtered/navigated-from year, or every training when none is featured.
  def featured_year
    return all_trainings_group if @featured_year_value.nil?
    years_by_value[@featured_year_value] || years.first
  end

  def all_trainings_group
    @all_trainings_group ||= self.class::YearGroup.new(year: nil, columns: columns, in_progress: false)
  end

  # The most recent year older than the featured one, for a year-over-year delta.
  def prior_year
    return nil unless featured_year&.year
    years.find { |group| group.year && group.year < featured_year.year }
  end

  # Stacked-column series by year, oldest to newest, for the hub card's mini chart.
  def chart_series
    ascending = years.reject { |group| group.year.nil? }.reverse
    self.class::STATUS_LABELS.map do |status, name|
      { name: name, data: ascending.map { |group| [ group.year.to_s, group.count_of(status) ] } }
    end
  end

  private

  def subject_class = Organization

  def subject_links
    @subject_links ||= subject_ids_by_event
  end

  def classify(organization, event)
    FacilitatorProgramStatus.for(organization, as_of: event.starts_on)
  end

  def subject_ids_by_event
    pairs_by_event(
      EventRegistrationOrganization.joins(:event_registration).merge(registrations),
      :organization_id
    )
  end

  def pairs_by_event(scope, subject_column)
    event_ids = @events.map(&:id)
    return {} if event_ids.empty?

    scope
      .where(event_registrations: { event_id: event_ids })
      .pluck(Arel.sql("event_registrations.event_id"), subject_column)
      .group_by(&:first)
      .transform_values { |rows| rows.map(&:last).uniq }
  end

  def registrations
    return EventRegistration.all if @attendance_status == EventRegistration::FILTER_ALL
    EventRegistration.attendance_status(@attendance_status)
  end

  # Lets the summary card render 0 rather than blank for a trainingless period.
  def empty_year_group(year)
    self.class::YearGroup.new(year: year, columns: [], in_progress: false)
  end

  def years_by_value
    @years_by_value ||= years.index_by(&:year)
  end

  def sorted(year_columns)
    year_columns.sort_by { |column| column.event.start_date || Time.zone.at(0) }
  end
end
