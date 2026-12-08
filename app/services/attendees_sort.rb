# Orders the attendees index's people by one roster column across the whole
# filtered list, so a sort spans every page. Each key mirrors what
# AttendeesRoster shows in that column, judged over the in-scope registrations.
# Blank values sort first ascending and last descending; ties fall back to name.
class AttendeesSort
  SORTS = %w[first last sector age organization program_status affiliation_status location scholarship ce events].freeze

  def initialize(people, registrations:)
    @people = people
    @registrations = registrations
  end

  def apply(sort, direction)
    return @people unless SORTS.include?(sort)

    dir = direction == "asc" ? "ASC" : "DESC"
    @people.reorder(Arel.sql("#{sort_sql(sort)} #{dir}")).order(:first_name, :last_name, :id)
  end

  private

  def sort_sql(sort)
    case sort
    when "first" then "people.first_name"
    when "last" then "people.last_name"
    when "sector" then primary_sector_sql
    when "age" then primary_age_group_sql
    when "organization" then organization_sql
    when "program_status" then program_status_sql
    when "affiliation_status" then affiliation_status_sql
    when "location" then location_sql
    when "scholarship" then exists_sql(Allocation.where(source_type: "Scholarship", allocatable_type: "EventRegistration", allocatable_id: person_registration_ids))
    when "ce" then exists_sql(ContinuingEducationRegistration.where(event_registration_id: person_registration_ids))
    when "events" then subquery(person_registrations.joins(:event).select("MAX(events.start_date)"))
    end
  end

  def person_registrations
    @registrations.where("event_registrations.registrant_id = people.id")
  end

  def person_registration_ids
    person_registrations.select(:id)
  end

  def primary_sector_sql
    subquery(SectorableItem.joins(:sector)
      .where(sectorable_type: "Person", is_primary: true)
      .where("sectorable_items.sectorable_id = people.id")
      .select("MIN(sectors.name)"))
  end

  # Age groups sort in their category order ("3-5" before "13-17"), not by name.
  def primary_age_group_sql
    subquery(CategorizableItem.joins(category: :category_type)
      .where(categorizable_type: "Person", is_primary: true, category_types: { name: AgeGroupTaggable::AGE_RANGE_CATEGORY_TYPE })
      .where("categorizable_items.categorizable_id = people.id")
      .select("MIN(categories.position)"))
  end

  def organization_sql
    subquery(EventRegistrationOrganization.joins(:organization)
      .where(event_registration_id: person_registration_ids)
      .select("MIN(organizations.name)"))
  end

  # The label AttendeesRoster shows: the first active address with a state
  # (upcased) or country, primary first, then most recently updated.
  def location_sql
    label = "COALESCE(NULLIF(UPPER(addresses.state), ''), NULLIF(addresses.country, ''))"
    subquery(Address.active
      .where(addressable_type: "Person")
      .where("addresses.addressable_id = people.id")
      .where("#{label} IS NOT NULL")
      .order(primary: :desc, updated_at: :desc)
      .limit(1)
      .select(label))
  end

  # Best status across the person's affiliations, in Affiliation::STATUSES order.
  def affiliation_status_sql
    cases = Affiliation::STATUSES.each_with_index.map do |status, rank|
      "WHEN #{exists_sql(Affiliation.with_status(status).where("affiliations.person_id = people.id"))} THEN #{rank}"
    end
    "(CASE #{cases.join(" ")} END)"
  end

  # Program status is judged in Ruby per linked org at its event's start date, so
  # each person's best status is ranked here and handed to SQL by person id.
  def program_status_sql
    ids_by_rank = program_status_rank_by_person.group_by(&:last).transform_values { |pairs| pairs.map(&:first) }
    return "NULL" if ids_by_rank.empty?

    cases = ids_by_rank.sort.map { |rank, ids| "WHEN people.id IN (#{ids.join(", ")}) THEN #{rank}" }
    "(CASE #{cases.join(" ")} END)"
  end

  def program_status_rank_by_person
    anchors = EventRegistrationOrganization.joins(event_registration: :event)
      .where(event_registration_id: @registrations.where(registrant_id: @people.unscope(:order, :includes).select(:id)).select(:id))
      .distinct
      .pluck(Arel.sql("event_registrations.registrant_id"), :organization_id, Arel.sql("events.start_date"))
    organizations = Organization.where(id: anchors.map(&:second).uniq).includes(:affiliations).index_by(&:id)
    status_by_anchor = {}

    anchors.each_with_object({}) do |(person_id, organization_id, start_date), ranks|
      organization = organizations[organization_id]
      next unless organization

      anchor = [ organization_id, start_date&.to_date ]
      status = status_by_anchor[anchor] ||= organization.facilitator_status_on(anchor.last)
      rank = FacilitatorProgramStatus::STATUSES.index(status)
      ranks[person_id] = [ ranks[person_id], rank ].compact.min
    end
  end

  def subquery(relation)
    "(#{relation.to_sql})"
  end

  def exists_sql(relation)
    "EXISTS (#{relation.select("1").to_sql})"
  end
end
