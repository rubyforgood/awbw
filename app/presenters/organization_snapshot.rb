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

  def ended_facilitator_count = @ended_facilitator_count ||= Person.facilitators_formerly_active_at(organization.id).count

  def renewing_membership_count = @renewing_membership_count ||= memberships.renewing.count

  def ending_membership_count = @ending_membership_count ||= memberships.ending.count

  def active_membership_count = renewing_membership_count + ending_membership_count

  def ended_membership_count = @ended_membership_count ||= memberships.lapsed.count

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
