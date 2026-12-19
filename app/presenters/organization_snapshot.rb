class OrganizationSnapshot
  attr_reader :organization

  def initialize(organization)
    @organization = organization.decorate
  end

  def sectors = @sectors ||= organization.active_facilitator_sectors

  def age_groups = @age_groups ||= organization.active_facilitator_age_groups

  def primary_contacts
    @primary_contacts ||= organization.affiliations.active.where(primary_contact: true)
      .includes(:person).filter_map(&:person).uniq
  end

  def facilitator_count = facilitator_ids.size

  # Counts trainings attended through any organization; someone who did both is in both counts.
  def live_trained_facilitator_count = trained_facilitator_ids(on_demand: false).size

  def on_demand_trained_facilitator_count = trained_facilitator_ids(on_demand: true).size

  def untrained_facilitator_count
    (facilitator_ids - trained_facilitator_ids(on_demand: false) - trained_facilitator_ids(on_demand: true)).size
  end

  # Active and ending carry the membership directory's meanings: both cover today, ending has renewal off.
  def active_membership_count = @active_membership_count ||= memberships.active.count

  def ending_membership_count = @ending_membership_count ||= memberships.ending.count

  def membership_count = active_membership_count + ending_membership_count

  # People whose membership ended and who have no current or upcoming one.
  def ended_member_count
    memberships.ended.where.not(person_id: Membership.where(end_date: Date.current..).select(:person_id))
      .distinct.count(:person_id)
  end

  private

  def memberships
    Membership.where(person_id: organization.affiliations.active.select(:person_id))
  end

  def facilitator_ids
    @facilitator_ids ||= organization.active_facilitators.map(&:id)
  end

  def trained_facilitator_ids(on_demand:)
    @trainings_attended ||= EventRegistration.attended.event_type("trainings")
      .where(registrant_id: facilitator_ids)
      .distinct.pluck(:registrant_id, "events.on_demand")
    @trainings_attended.filter_map { |person_id, format| person_id if format == on_demand }
  end
end
