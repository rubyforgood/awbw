# Cross-event breakdown datasets for the training-attendees index charts — the
# aggregate counterpart to EventDashboard's breakdown methods, computed over the
# whole filtered attendee population (not one page). Method names/return shapes
# match EventDashboard so the shared _registrant_breakdowns partial reads either.
#
# Sourced from each person's profile (sectors, age groups, categories) and from the
# orgs, locations, scholarships, and CE tied to their attended-training registrations.
class AttendeesBreakdowns
  # events: the events whose registrations may be counted (for the attendees index,
  # the viewer's reportable events narrowed by the active filters), so the
  # org/scholarship/CE breakdowns never draw on an event the viewer isn't allowed to
  # see — or one outside the current filter.
  # registrations: the registration scope those breakdowns draw from — attended
  # registrations by default, or any active ones when a caller (e.g. the recipients
  # charts) wants a single event's people regardless of attendance.
  # as_of: the date program status is judged on. A caller scoped to one event passes
  # that event's start date so its verdicts match the event's own dashboard; the
  # cross-event index leaves it nil, anchoring on the start of the current year.
  def initialize(people, events: Event.all, registrations: EventRegistration.attended, as_of: nil)
    @people = people
    @events = events
    @registrations = registrations
    @as_of = as_of
  end

  def registrant_count
    person_ids.size
  end

  # --- Sectors ---------------------------------------------------------------

  def primary_sectors
    Sector.where(id: primary_sector_counts.keys).order(:name)
  end

  def primary_sector_counts
    @primary_sector_counts ||= distinct_person_counts(sector_rows.select { |_, _, primary| primary }) { |row| row[1] }
  end

  def sectors
    Sector.where(id: sector_counts.keys).order(:name)
  end

  def sector_counts
    @sector_counts ||= distinct_person_counts(sector_rows) { |row| row[1] }
  end

  # --- Age groups ------------------------------------------------------------

  def age_groups
    Category.age_ranges.where(id: age_group_counts.keys).ordered_by_position_and_name
  end

  def age_group_counts
    @age_group_counts ||= distinct_person_counts(age_rows.select { |_, _, primary| primary }) { |row| row[1] }
  end

  def all_age_groups
    Category.age_ranges.where(id: all_age_group_counts.keys).ordered_by_position_and_name
  end

  def all_age_group_counts
    @all_age_group_counts ||= distinct_person_counts(age_rows) { |row| row[1] }
  end

  # --- Referral source -------------------------------------------------------

  # Referral-source answers as [ label, count ] rows, counting distinct people per
  # answer across the scoped events (like the age/sector cards).
  def referral_source_counts
    @referral_source_counts ||= distinct_person_counts(referral_rows) { |row| row[1] }
      .sort_by { |label, count| [ -count, label ] }
  end

  # --- Locations -------------------------------------------------------------

  def state_counts
    @state_counts ||= state_registrant_ids_by_state.transform_values(&:size)
  end

  def country_counts
    @country_counts ||= country_registrant_ids_by_country.transform_values(&:size)
  end

  def school_district_counts
    @school_district_counts ||= school_district_registrant_ids_by_district.transform_values(&:size)
  end

  # --- Profile categories (life experiences) ---------------------------------

  def life_experiences
    Category.where(id: life_experience_counts.keys).order(:name)
  end

  def life_experience_counts
    @life_experience_counts ||= category_counts("StoryPopulation")
  end

  # --- Organizations + program status ----------------------------------------

  def organizations
    # Preload affiliations: program-status classification (facilitator_status_on)
    # reads the loaded association rather than re-querying per org.
    @organizations ||= Organization.where(id: org_registrant_pairs.map(&:first).uniq).includes(:affiliations).order(:name)
  end

  def organization_counts
    @organization_counts ||= org_registrant_pairs
      .group_by(&:first)
      .transform_values { |rows| rows.map(&:last).uniq.size }
  end

  def scholarship_recipient_count_by_org
    recipient_ids = scholarship_recipient_ids.to_set
    org_registrant_pairs
      .group_by(&:first)
      .transform_values { |rows| rows.map(&:last).uniq.count { |person_id| recipient_ids.include?(person_id) } }
      .select { |_, count| count.positive? }
  end

  def program_status_counts
    @program_status_counts ||= program_status_by_organization.each_with_object({ new: 0, ongoing: 0, reinstated: 0 }) do |(_org_id, status), counts|
      counts[status] += 1 if counts.key?(status)
    end
  end

  # --- Scholarships + CE -----------------------------------------------------

  def scholarship_recipient_count
    scholarship_recipient_ids.size
  end

  # Counted CE only (approved, not lapsed past its payment deadline), matching EventDashboard.
  def ce_registrant_ids
    @ce_registrant_ids ||= ContinuingEducationRegistration.counted
      .joins(:event_registration)
      .where(event_registration_id: registration_ids)
      .distinct
      .pluck(Arel.sql("event_registrations.registrant_id"))
  end

  # --- Cities ----------------------------------------------------------------

  # Attendees grouped by their location's city on their attended-training
  # registrations, with scholarship recipients per city — the shared
  # "Registrants by city" breakdown, aggregated across all trainings.
  def registrant_city_breakdown
    @registrant_city_breakdown ||= RegistrantCityBreakdown.new(
      city_registrant_pairs: locations.rows.map { |row| [ row.city_label, row.registrant_id ] },
      scholarship_recipient_ids: scholarship_recipient_ids
    )
  end

  # --- Person ids per breakdown row ------------------------------------------
  # Mirrors EventDashboard's `*_registrant_ids_by_*` names so the shared breakdown
  # partial can build a drill-in from either source. Every one of these regroups
  # rows already loaded for the counts — no extra queries.

  def registrant_ids
    person_ids
  end

  def primary_sector_registrant_ids_by_sector
    @primary_sector_registrant_ids_by_sector ||= person_ids_by(sector_rows.select { |_, _, primary| primary }) { |row| row[1] }
  end

  def sector_registrant_ids_by_sector
    @sector_registrant_ids_by_sector ||= person_ids_by(sector_rows) { |row| row[1] }
  end

  def age_group_registrant_ids_by_category
    @age_group_registrant_ids_by_category ||= person_ids_by(age_rows.select { |_, _, primary| primary }) { |row| row[1] }
  end

  def all_age_group_registrant_ids_by_category
    @all_age_group_registrant_ids_by_category ||= person_ids_by(age_rows) { |row| row[1] }
  end

  def life_experience_registrant_ids_by_category
    @life_experience_registrant_ids_by_category ||= person_ids_by(category_rows("StoryPopulation")) { |row| row[1] }
  end

  def state_registrant_ids_by_state
    locations.registrant_ids_by_state
  end

  def country_registrant_ids_by_country
    locations.registrant_ids_by(:country)
  end

  def school_district_registrant_ids_by_district
    @school_district_registrant_ids_by_district ||= affiliation_district_pairs
      .group_by(&:first)
      .transform_values { |pairs| pairs.map(&:last).uniq }
  end

  def organization_registrant_ids_by_org
    @organization_registrant_ids_by_org ||= org_registrant_pairs
      .group_by(&:first)
      .transform_values { |pairs| pairs.map(&:last).uniq }
  end

  # { :new/:ongoing/:reinstated => person ids } — a person lands in a status if any
  # of their linked orgs has it, so the buckets can overlap.
  def program_status_registrant_ids
    @program_status_registrant_ids ||= organization_registrant_ids_by_org
      .each_with_object({ new: [], ongoing: [], reinstated: [] }) do |(org_id, ids), map|
        status = program_status_by_organization[org_id]
        map[status]&.concat(ids)
      end
      .transform_values(&:uniq)
  end

  def scholarship_registrant_ids
    scholarship_recipient_ids
  end

  def other_sector_response_registrant_ids
    other_sector_responses.map(&:owner_id).uniq
  end

  # --- Free-text "Other" sector responses ------------------------------------

  def other_sector_response_count
    other_sector_responses.map(&:owner_id).uniq.size
  end

  def other_sector_response_rows
    other_sector_responses
      .group_by(&:normalized_text)
      .map { |_normalized, responses| ids = responses.map(&:owner_id).uniq; [ responses.first.text, ids.size, ids ] }
      .sort_by { |text, count, _ids| [ -count, text.downcase ] }
  end

  private

  def person_ids
    # Strip any includes/order the caller attached: one of the roster's eager-loads
    # (age_range_categorizable_items) carries a scoped WHERE that would otherwise
    # turn `.ids` into a filtering JOIN and drop people with no age tag.
    @person_ids ||= @people.except(:includes, :eager_load, :preload, :order).ids
  end

  def scoped_registrations
    @scoped_registrations ||= @registrations.where(registrant_id: person_ids, event_id: @events.select(:id))
  end

  def registration_ids
    @registration_ids ||= scoped_registrations.pluck(:id)
  end

  def sector_rows
    @sector_rows ||= SectorableItem
      .where(sectorable_type: "Person", sectorable_id: person_ids)
      .pluck(:sectorable_id, :sector_id, :is_primary)
  end

  def age_rows
    @age_rows ||= CategorizableItem
      .joins(category: :category_type)
      .where(categorizable_type: "Person", categorizable_id: person_ids, category_types: { name: "AgeRange" })
      .pluck(:categorizable_id, :category_id, :is_primary)
  end

  # [ [ person_id, label ], ... ] for referral answers, folding a "specify" answer
  # ("Other: Facebook") to its option label.
  def referral_rows
    @referral_rows ||= FormAnswer
      .joins(:form_field, :form_submission)
      .where(form_fields: { field_identifier: FormField::REFERRAL_SOURCE_FIELD_IDENTIFIER })
      .where(form_submissions: { event_id: @events.select(:id), person_id: person_ids })
      .pluck(Arel.sql("form_submissions.person_id"), :submitted_answer)
      .flat_map do |person_id, submitted_answer|
        submitted_answer.to_s.split(", ").map(&:strip).reject(&:blank?).map do |raw|
          base = raw.split(": ", 2).first
          [ person_id, FormField.specify_option?(base) ? base : raw ]
        end
      end
  end

  def category_counts(category_type_name)
    distinct_person_counts(category_rows(category_type_name)) { |row| row[1] }
  end

  # [ [ person_id, category_id ], ... ] for one category type, memoized so the
  # counts and the id maps share a single query.
  def category_rows(category_type_name)
    @category_rows ||= {}
    @category_rows[category_type_name] ||= CategorizableItem
      .joins(category: :category_type)
      .where(categorizable_type: "Person", categorizable_id: person_ids, category_types: { name: category_type_name })
      .pluck(:categorizable_id, :category_id)
  end

  # { key => distinct person ids }, grouping [ person_id, ... ] rows by the block.
  def person_ids_by(rows)
    rows.group_by { |row| yield(row) }.transform_values { |grouped| grouped.map(&:first).uniq }
  end

  def locations
    @locations ||= PersonLocations.new(scoped_registrations.select(:registrant_id), on: @as_of)
  end

  def org_registrant_pairs
    @org_registrant_pairs ||= EventRegistrationOrganization
      .joins(:event_registration)
      .where(event_registration_id: registration_ids)
      .pluck(:organization_id, Arel.sql("event_registrations.registrant_id"))
  end

  # [ [ district, person_id ], ... ] for each organization an attendee registered under
  # (or holds an affiliation tied to their registration at):
  # the address on their affiliation there, whichever registration it's tied to (a
  # current one first), else the organization's only address. Attendees with neither, or
  # whose address has a blank district, are absent. Someone who registered under more
  # than one district appears once per district.
  def affiliation_district_pairs
    @affiliation_district_pairs ||= begin
      pairs = (org_registrant_pairs + tied_affiliation_pairs).uniq
      address_ids = affiliation_address_ids(pairs)
      sole = sole_address_ids(pairs.map(&:first).uniq)
      address_by_pair = pairs.to_h { |pair| [ pair, address_ids[pair] || sole[pair.first] ] }
      district_by_address_id = Address
        .active
        .where(id: address_by_pair.values.compact.uniq)
        .where.not(district: [ nil, "" ])
        .pluck(:id, :district)
        .to_h
      address_by_pair.filter_map do |(_org_id, person_id), address_id|
        district = district_by_address_id[address_id]
        [ district, person_id ] if district
      end.uniq
    end
  end

  def tied_affiliation_pairs
    Affiliation.where(event_registration_id: registration_ids).pluck(:organization_id, :person_id)
  end

  def affiliation_address_ids(pairs)
    return {} if pairs.empty?

    Affiliation
      .where(organization_id: pairs.map(&:first).uniq, person_id: pairs.map(&:last).uniq)
      .where.not(organization_address_id: nil)
      .order(Arel.sql("affiliations.end_date IS NULL DESC, affiliations.updated_at DESC"))
      .pluck(:organization_id, :person_id, :organization_address_id)
      .each_with_object({}) { |(org_id, person_id, address_id), ids| ids[[ org_id, person_id ]] ||= address_id }
  end

  def sole_address_ids(organization_ids)
    return {} if organization_ids.empty?

    Address.active
      .where(addressable_type: "Organization", addressable_id: organization_ids)
      .group(:addressable_id).having("COUNT(*) = 1")
      .pluck(:addressable_id, Arel.sql("MIN(addresses.id)"))
      .to_h
  end

  # Judged on #as_of — the event's start date when the caller is scoped to one,
  # otherwise nil, which FacilitatorProgramStatus anchors on the start of the
  # current year. Either way it matches what the breakdown card's note says.
  # Symbols here — these feed counts and drill-in buckets, not a badge.
  def program_status_by_organization
    @program_status_by_organization ||= organizations.to_h do |organization|
      [ organization.id, organization.facilitator_status_on(@as_of) ]
    end
  end

  def scholarship_recipient_ids
    @scholarship_recipient_ids ||= Scholarship
      .not_declined
      .joins(:allocation)
      .where(allocations: { allocatable_type: "EventRegistration", allocatable_id: registration_ids + transferred_from_registration_ids })
      .distinct
      .pluck(:recipient_id)
  end

  # A transfer's award stays on the registration it was given on, at any earlier stop, matching
  # EventDashboard#recognized_scholarships.
  def transferred_from_registration_ids
    transferred_in_ids = scoped_registrations.transferred_in.ids
    chains = TransferChains.new(transferred_in_ids)
    transferred_in_ids.flat_map { |id| chains.earlier_stop_ids(id) }.uniq
  end

  def other_sector_responses
    @other_sector_responses ||= OtherResponse
      .sectors
      .visible
      .where(owner_type: "Person", owner_id: person_ids)
      .order(:id)
      .to_a
  end

  # Distinct-person count per key, grouping the given [ person_id, key, ... ] rows
  # by the block's key.
  def distinct_person_counts(rows)
    rows.group_by { |row| yield(row) }.transform_values { |grouped| grouped.map(&:first).uniq.size }
  end
end
