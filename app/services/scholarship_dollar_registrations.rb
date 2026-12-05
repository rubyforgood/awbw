# Which registration a scholarship's dollars count toward. An award's record stays
# on the registration it was issued on, but once that registration transfers, its
# dollars count at the latest training transferred into that still holds money
# (not cancelled / no-show), else at the original.
class ScholarshipDollarRegistrations
  # registration_ids: the registrations a report counts dollars for, or award
  # registrations to re-key with #counting_registration_id.
  def initialize(registration_ids)
    @registration_ids = registration_ids.to_set
  end

  # Registrations whose awards count toward the given ones — query allocations by
  # these, then re-key each award with #counting_registration_id.
  def award_registration_ids
    @award_registration_ids ||= chains.ids.select { |id| @registration_ids.include?(counting_registration_id(id)) }
  end

  # The latest later stop that still holds money, matching Scholarship#award_registration.
  def counting_registration_id(award_registration_id)
    chains.later_stop_ids(award_registration_id).reverse
      .find { |id| chains.stop(id).status.in?(EventRegistration::MONEY_STATUSES) } || award_registration_id
  end

  private

  def chains
    @chains ||= TransferChains.new(@registration_ids)
  end
end
