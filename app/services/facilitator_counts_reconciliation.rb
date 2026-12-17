# Lines up each yearly count three ways — the portal's affiliations, what the FileMaker
# archive can show, and what staff reported in the spreadsheets — so staff can see
# where they disagree. It only reports; staff decide which source is right.
class FacilitatorCountsReconciliation
  REPORTED_PATH = Rails.root.join("config/reported_facilitator_counts.yml")
  ATTENDED_VALUES = %w[ 1 Yes ].freeze
  LOG_LEADER = "data->>'$.LeaderID'".freeze
  LOG_PROJECT = "data->>'$.ProjectID'".freeze

  Metric = Data.define(:key, :label, :filemaker_label, :link_params)
  Line = Data.define(:year, :portal, :filemaker, :reported, :link_params) do
    def difference = portal && reported && portal - reported
  end
  Training = Data.define(:code, :year, :reported, :listed, :event, :attended)

  METRICS = [
    Metric.new(:facilitators, "Active facilitators", "Logged a workshop", {}),
    Metric.new(:la_facilitators, "Active LA County facilitators", nil, { region: "la_county" }),
    Metric.new(:programs, "Active programs", "Logged a workshop", {}),
    Metric.new(:la_programs, "Active LA County programs", nil, { region: "la_county" }),
    Metric.new(:states, "States with an active program", nil, {})
  ].freeze

  def initialize(counts: FacilitatorCounts.new)
    @counts = counts
  end

  def years
    @years ||= (reported_years.keys + filemaker.values.flat_map(&:keys))
      .uniq.select { |year| year <= Date.current.year }.sort.reverse
  end

  def lines(metric)
    years.map do |year|
      Line.new(
        year: year,
        portal: @counts.row(year)&.public_send(metric.key),
        filemaker: filemaker[metric.key]&.dig(year),
        reported: reported_years.dig(year, metric.key.to_s),
        link_params: { kind: "facilitator", active_year: year, **metric.link_params }
      )
    end
  end

  # Portal program types beside the sheet's program list tab and its trainee rows.
  def program_type_years
    reported_years.select { |_year, values| values.key?("trainee_program_types") }.keys.sort.reverse.map do |year|
      {
        year: year,
        portal: @counts.row(year)&.program_types,
        program_list: reported_years.dig(year, "program_list")&.transform_keys(&:to_sym),
        trainee_rows: reported_years.dig(year, "trainee_program_types")&.transform_keys(&:to_sym)
      }
    end
  end

  def trainings
    events = Event.where(abbreviation: reported.fetch("trainings").keys).index_by(&:abbreviation)
    attended = EventRegistration.where(event_id: events.values.map(&:id), status: "attended").group(:event_id).count
    reported.fetch("trainings").map do |code, values|
      event = events[code]
      Training.new(
        code: code, year: 2000 + code[3, 2].to_i,
        reported: values["reported"], listed: values["listed"],
        event: event, attended: event && attended.fetch(event.id, 0)
      )
    end.reverse
  end

  # FileMaker training events (titled or categorized as a training) and who attended them, by year.
  def filemaker_trainings
    @filemaker_trainings ||= begin
      events = FmEvent.where("data->>'$.Title' LIKE '%rain%' OR data->>'$.Category' LIKE '%rain%'")
        .pluck(:fm_id, Arel.sql("data->>'$.Year'")).to_h
      attended = FmParticipant.where("data->>'$.Attended' IN (?)", ATTENDED_VALUES)
        .where("data->>'$.EventID' IN (?)", events.keys.presence || [ "" ])
        .group(Arel.sql("data->>'$.EventID'")).count
      events.each_with_object(Hash.new(0)) do |(fm_id, year), totals|
        totals[year.to_i] += attended.fetch(fm_id, 0) if year.to_s.match?(/\A\d{4}\z/)
      end.sort.reverse.to_h
    end
  end

  private

  def reported
    @reported ||= YAML.load_file(REPORTED_PATH)
  end

  def reported_years
    @reported_years ||= reported.fetch("years").transform_keys(&:to_i)
  end

  def filemaker
    @filemaker ||= {
      facilitators: logged_per_year(LOG_LEADER),
      programs: logged_per_year(LOG_PROJECT)
    }
  end

  def logged_per_year(column)
    FmWorkshopLog.where(Arel.sql(column).not_eq(""))
      .group(Arel.sql("data->>'$.Year__c'"))
      .distinct.count(Arel.sql(column))
      .each_with_object({}) { |(year, count), totals| totals[year.to_i] = count if year.to_s.match?(/\A\d{4}\z/) }
  end
end
