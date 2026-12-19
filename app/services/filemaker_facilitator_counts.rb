# Yearly facilitator and program counts read straight from the FileMaker Personnel archive, shown
# beside the portal's on the counts page. FileMaker never recorded when someone stopped, so an
# Inactive row ends where PersonnelEnd places it (the evidence the import used), and an Active
# row runs until its project closed.
class FilemakerFacilitatorCounts
  ACTIVE = "active"

  Row = Data.define(:year, :facilitators, :programs, :program_types)
  Stint = Data.define(:person_id, :project_id, :start_date, :end_date) do
    def facilitator? = true
    def zero_length? = start_date == end_date
    def active_in?(year) = start_date <= Date.new(year, 12, 31) && (end_date.nil? || end_date >= Date.new(year))
  end

  def row(year) = rows[year]

  private

  def rows
    @rows ||= begin
      first = stints.map { |stint| stint.start_date.year }.min
      first ? (first..Date.current.year).index_with { |year| row_for(year) } : {}
    end
  end

  def row_for(year)
    active = stints.select { |stint| stint.active_in?(year) }
    Row.new(year: year, facilitators: active.map(&:person_id).uniq.size, programs: active.map(&:project_id).uniq.size,
            program_types: program_types(year))
  end

  def program_types(year)
    counts = FacilitatorProgramStatus::STATUSES.index_with(0)
    stints.select { |stint| stint.start_date.year == year }.group_by(&:project_id).each do |project_id, started|
      counts[FacilitatorProgramStatus.new(by_project[project_id], as_of: started.map(&:start_date).min).status] += 1
    end
    counts
  end

  def by_project
    @by_project ||= stints.group_by(&:project_id)
  end

  def stints
    @stints ||= begin
      ends = AffiliationServices::PersonnelEnd.new
      FmPersonnel.find_each.filter_map { |row| stint(row, ends) }.reject(&:zero_length?)
    end
  end

  def stint(row, ends)
    data = row.data
    start = FilemakerValues.parse_date(data["DateEntered"])
    person = data["PersonID"].to_s.strip.presence
    project = data["ProjectID"].to_s.strip.presence
    return unless start && person && project

    Stint.new(person_id: person, project_id: project, start_date: start, end_date: end_date(row, ends, start))
  end

  def end_date(row, ends, start)
    return ends.project_closed_on(row.data["ProjectID"]) if row.data["Status"].to_s.squish.casecmp?(ACTIVE)

    ends.for(row).first || start
  end
end
