# Lines up yearly portal counts against what the FileMaker archive holds for the same year,
# so staff can see where the two disagree. It only reports; staff decide which is right.
#
# FileMaker Personnel rows carry an entry date but no end date, so "started" counts compare
# like for like, while "active" counts can only be set beside who logged a workshop.
class FacilitatorCountsReconciliation
  ATTENDED_VALUES = %w[ 1 yes ].freeze
  # From late 2024, FileMaker often records attendance only in Status ("Registered Attended").
  ATTENDED_STATUS = /\battended\b/i
  # A training is a dated event in the Training category, or titled with its TAC code; the
  # interest, scholarship, CE and check-in lists that share a TAC title are not.
  TRAINING_TITLE = /\ATAC\d{3}\b/
  NOT_A_TRAINING = /interest|scholarship|continuing education|check.?in|applicant|registration|outreach|waiting|wellness/i

  Metric = Data.define(:key, :label, :portal_label, :filemaker_label, :filter)
  Line = Data.define(:year, :portal, :filemaker, :filters) do
    def difference = portal && filemaker && portal - filemaker
  end

  METRICS = [
    Metric.new(:started, "Facilitators who started", "People whose FA started",
               "People on Personnel rows entered that year", :start_year),
    Metric.new(:programs_started, "Programs adding a facilitator", "Programs with an FA started",
               "Projects on Personnel rows entered that year", :start_year),
    Metric.new(:facilitators, "Active facilitators", "People with an FA active that year",
               "People who logged a workshop that year", :active_year),
    Metric.new(:programs, "Active programs", "Programs with an FA active that year",
               "Projects that logged a workshop that year", :active_year),
    Metric.new(:trained, "Trained", "People who attended a portal facilitator training",
               "People who attended a FileMaker training event", :trained_year)
  ].freeze

  def initialize(counts: FacilitatorCounts.new)
    @counts = counts
  end

  def years
    @years ||= begin
      first = filemaker.values.flat_map(&:keys).min
      first ? (first..Date.current.year).to_a.reverse : []
    end
  end

  def lines(metric)
    years.map do |year|
      Line.new(
        year: year,
        portal: @counts.row(year)&.public_send(metric.key),
        filemaker: filemaker.dig(metric.key, year),
        filters: metric.filter && { kind: "facilitator", metric.filter => year }
      )
    end
  end

  private

  def filemaker
    @filemaker ||= {
      started: distinct_per_year(personnel, "PersonID"),
      programs_started: distinct_per_year(personnel, "ProjectID"),
      facilitators: distinct_per_year(workshop_logs, "LeaderID"),
      programs: distinct_per_year(workshop_logs, "ProjectID"),
      trained: distinct_per_year(training_attendance, "ParticipantID")
    }
  end

  def personnel
    @personnel ||= dated(FmPersonnel.pluck(:data), "DateEntered")
  end

  def workshop_logs
    @workshop_logs ||= dated(FmWorkshopLog.pluck(:data), "WorkshopDate")
  end

  def training_attendance
    @training_attendance ||= begin
      events = FmEvent.pluck(:fm_id, :data).filter_map do |fm_id, data|
        date = FilemakerValues.parse_date(data["EventDate"])
        [ fm_id, date ] if date && training?(data)
      end.to_h
      participants = FmParticipant.where("fm_participants.data->>'$.EventID' IN (?)", events.keys.presence || [ "" ]).pluck(:data)
      participants.filter_map do |data|
        date = events[data["EventID"]]
        [ date, data ] if date && attended?(data)
      end
    end
  end

  def attended?(data)
    ATTENDED_VALUES.include?(data["Attended"].to_s.strip.downcase) || data["Status"].to_s.match?(ATTENDED_STATUS)
  end

  def training?(data)
    title = data["Title"].to_s.strip
    (data["Category"].to_s.strip.casecmp?("Training") || title.match?(TRAINING_TITLE)) && !title.match?(NOT_A_TRAINING)
  end

  def dated(rows, field)
    rows.filter_map do |data|
      date = FilemakerValues.parse_date(data[field])
      [ date, data ] if date
    end
  end

  def distinct_per_year(dated_rows, field)
    dated_rows.each_with_object(Hash.new { |hash, year| hash[year] = Set.new }) do |(date, data), years|
      value = data[field].to_s.strip
      years[date.year] << value if value.present?
    end.transform_values(&:size)
  end
end
