# Yearly facilitator and program counts read from Facilitator affiliations, so staff
# don't rebuild them by hand in spreadsheets. Each count has a matching affiliations
# index filter (`active_year`, `start_year`, `region`) so the rows behind it can be listed.
class FacilitatorCounts
  US_COUNTRIES = [ nil, "", Address::DEFAULT_COUNTRY ].freeze

  Row = Data.define(
    :year, :facilitators, :la_facilitators, :new_facilitators, :trained, :started, :programs, :la_programs, :states, :countries, :program_types
  ) do
    def programs_started = program_types.values.sum
  end

  def rows
    @rows ||= years.reverse_each.map { |year| row_for(year) }
  end

  def row(year) = rows.find { |row| row.year == year }

  def years
    first = [ affiliations.filter_map(&:start_date).min&.year, trained.keys.min ].compact.min
    first ? (first..Date.current.year).to_a : []
  end

  private

  def row_for(year)
    active = affiliations.select { |affiliation| active_in?(affiliation, year) }
    la_active = active.select { |affiliation| la_org_ids.include?(affiliation.organization_id) }
    Row.new(
      year: year,
      facilitators: active.map(&:person_id).uniq.size,
      la_facilitators: la_active.map(&:person_id).uniq.size,
      new_facilitators: first_years.count { |_person_id, first_year| first_year == year },
      trained: trained[year],
      started: affiliations.select { |affiliation| affiliation.start_date.year == year }.map(&:person_id).uniq.size,
      programs: active.map(&:organization_id).uniq.size,
      la_programs: la_active.map(&:organization_id).uniq.size,
      states: active.filter_map { |affiliation| us_states[affiliation.organization_id] }.uniq.size,
      countries: active.filter_map { |affiliation| other_countries[affiliation.organization_id] }.uniq.size,
      program_types: program_types(year)
    )
  end

  # Each program with an FA started this year, by its program type on its first such start.
  def program_types(year)
    counts = FacilitatorProgramStatus::STATUSES.index_with(0)
    affiliations.select { |affiliation| affiliation.start_date.year == year }
      .group_by(&:organization_id)
      .each do |organization_id, started|
        as_of = started.map(&:start_date).min
        counts[FacilitatorProgramStatus.new(by_org[organization_id], as_of: as_of).status] += 1
      end
    counts
  end

  def active_in?(affiliation, year)
    affiliation.start_date <= Date.new(year, 12, 31) &&
      (affiliation.end_date.nil? || affiliation.end_date >= Date.new(year))
  end

  def affiliations
    @affiliations ||= Affiliation.counted.select(:id, :type, :person_id, :organization_id, :start_date, :end_date).to_a
  end

  # People who attended a portal facilitator training that year; nil before the portal ran any.
  def trained
    @trained ||= EventRegistration.joins(:event).merge(Event.facilitator_trainings)
      .where(status: "attended").where.not(registrant_id: nil)
      .pluck(Arel.sql("YEAR(events.start_date)"), :registrant_id)
      .group_by(&:first)
      .transform_values { |pairs| pairs.map(&:last).uniq.size }
  end

  def first_years
    @first_years ||= affiliations.group_by(&:person_id).transform_values { |rows| rows.map(&:start_date).min.year }
  end

  def by_org
    @by_org ||= affiliations.group_by(&:organization_id)
  end

  def la_org_ids
    @la_org_ids ||= Address.organizations_in_la_county.distinct.pluck(:addressable_id).to_set
  end

  # Each organization's state, read from its primary active US address.
  def us_states
    @us_states ||= locations.filter_map { |organization_id, state, country| [ organization_id, state ] if state.present? && us?(country) }.to_h
  end

  # Each organization's country, when its primary active address is outside the US.
  def other_countries
    @other_countries ||= locations.filter_map { |organization_id, _state, country| [ organization_id, country ] unless us?(country) }.to_h
  end

  def us?(country) = US_COUNTRIES.include?(country)

  def locations
    @locations ||= Address.active.where(addressable_type: "Organization")
      .order(primary: :desc, id: :asc)
      .pluck(:addressable_id, :state, :country)
      .uniq(&:first)
  end
end
