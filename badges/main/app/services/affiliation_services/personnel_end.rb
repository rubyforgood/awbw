module AffiliationServices
  # When an Inactive FileMaker Personnel row stopped (ADR-0011 layer 2). FileMaker never recorded
  # it, so it's read from the first evidence that fits: the never-started note, the latest dated
  # entry in their notes saying they stopped, the project's close date, then the workshop logs
  # and the day the row was last saved, else December 31 of the year they started. Each answer
  # is [date, source], with the source a key of PersonnelImportNote::END_SOURCES.
  class PersonnelEnd
    include FilemakerValues

    LEFT_NOTE = /\bno longer (with|at|works|employed)\b|\bleft\b/i
    FULL_DATE = %r{\b\d{1,2}/\d{1,2}/\d{2,4}\b}
    MONTH_YEAR = %r{\b(\d{1,2})/(\d{4})\b}
    STOPPED = /no longer|inactiv|deactivat|removed|not active/i
    STILL_FACILITATING = /(?:removed|deactivated) as (?:a )?user in TalentLMS|no longer (?:be )?(?:the |a )?(?:program |\w+'s )?liaison/i
    NEVER_STARTED = /never started/i

    def initialize
      @projects = FmProject.all.index_by(&:fm_id)
      load_workshop_logs
    end

    def for(row)
      data = row.data
      start = parse_date(data["DateEntered"])
      return [ start, :never_started ] if start && data["Notes"].to_s.match?(NEVER_STARTED)

      noted = start && noted_end(data["Notes"].to_s, start)
      return [ noted, :notes ] if noted

      closed = project_closed_on(data["ProjectID"])
      return [ closed, :project_closed ] if closed
      return [] unless start

      project = data["ProjectID"].to_s.strip
      candidates = {
        own_log: @own_logs[[ data["PersonID"].to_s.strip, project ]],
        saved: parse_date(data["DateTimeModified"]),
        project_log: @project_logs[project],
        stand_in: [ start.end_of_year, Date.yesterday ].min
      }
      order = data["Notes"].to_s.match?(LEFT_NOTE) ? %i[saved own_log project_log stand_in] : %i[own_log saved project_log stand_in]
      source = order.find { |key| candidates[key]&.between?(start, Date.yesterday) }
      source ? [ candidates[source], source ] : []
    end

    def project_closed_on(project_code)
      project = @projects[project_code.to_s.strip]
      return unless project

      parse_date(project.data["CloseDate"]) || parse_date(project.data["EndDate"])
    end

    private

    def load_workshop_logs
      @own_logs = {}
      @project_logs = {}
      FmWorkshopLog.pluck(Arel.sql("JSON_UNQUOTE(JSON_EXTRACT(data, '$.LeaderID'))"),
                          Arel.sql("JSON_UNQUOTE(JSON_EXTRACT(data, '$.ProjectID'))"),
                          Arel.sql("JSON_UNQUOTE(JSON_EXTRACT(data, '$.WorkshopDate'))")).each do |leader, project, date|
        held_on = parse_date(date)
        next unless held_on && project.present?

        latest(@project_logs, project.strip, held_on)
        latest(@own_logs, [ leader.to_s.strip, project.strip ], held_on) if leader.present?
      end
    end

    def latest(index, key, date)
      index[key] = date if index[key].nil? || date > index[key]
    end

    # Notes read as dated entries ("1/5/2012: No longer at agency.", "no longer at program 01/2011").
    # Each date owns the text after it, or the text before it when nothing follows. The latest
    # entry saying they stopped wins; a month and year means the 1st of that month.
    def noted_end(notes, start)
      notes = notes.gsub(STILL_FACILITATING, " ")
      tokens = []
      notes.scan(FULL_DATE) { tokens << [ Regexp.last_match.begin(0), Regexp.last_match.end(0), note_date(Regexp.last_match[0]) ] }
      notes.scan(MONTH_YEAR) do
        match = Regexp.last_match
        next if tokens.any? { |from, to, _| match.begin(0) >= from && match.begin(0) < to }

        tokens << [ match.begin(0), match.end(0), Date.new(match[2].to_i, match[1].to_i.clamp(1, 12), 1) ]
      end
      tokens.sort_by!(&:first)
      stopped = tokens.each_with_index.filter_map do |(from, to, date), index|
        following = notes[to...(tokens[index + 1]&.first || notes.length)]
        preceding = notes[(index.zero? ? 0 : tokens[index - 1][1])...from]
        text = following.strip.length > 2 ? following : preceding
        date if date && text.match?(STOPPED) && date.between?(start, Date.yesterday)
      end
      stopped.max
    end

    # Staff typed notes as things happened, so a two-digit year is the latest one already reached.
    def note_date(text)
      month, day, year = text.split("/").map(&:to_i)
      year += year <= Date.current.year % 100 ? 2000 : 1900 if year < 100
      Date.new(year, month, day) if Date.valid_date?(year, month, day)
    end
  end
end
