module EventRegistrationServices
  # Moves a registrant's CE credit when they transfer events, keeping two records
  # so each event holds its own money (issue #1944):
  #   * the source keeps a paid $0-hours stub — its payments count at the original
  #     event, and it still surfaces in that event's CE searches;
  #   * the destination gets a live record carrying the hours and the outstanding
  #     balance, where new payments are received and the certificate is earned.
  # Every stop of a chain splits the same way, so each keeps the CE money paid there.
  #
  # Runs inside the transfer transaction, after the destination is saved.
  class TransferContinuingEducation
    def initialize(transferred_out:, destination:)
      @transferred_out = transferred_out
      @destination = destination
    end

    def call
      ContinuingEducationRegistration.where(event_registration_id: @transferred_out.id).each { |ce| split(ce) }
    end

    # Inverse of a split: fold each destination live record back into the source
    # stub it was split from (matched by license), restoring the source's single
    # record with its hours, full cost, and every payment. Destination records with
    # no matching stub (independently created there) are left untouched. Must run
    # while the destination is still linked, before RevertTransfer unlinks it. (#1944)
    def revert
      ContinuingEducationRegistration.where(event_registration_id: @transferred_out.id).each do |stub|
        dest_ce = destination_ce_for(stub.professional_license_id)
        merge_into(stub, dest_ce) if dest_ce
      end
    end

    private

    # Split one source CE into a paid stub here (hours zeroed, cost = the amount
    # already paid) plus a live record on the destination carrying the hours and
    # the outstanding balance. Skips creation if the destination already carries a
    # record for that license (the person was independently registered there).
    def split(ce)
      unless destination_ce_for(ce.professional_license_id)
        @destination.continuing_education_registrations.create!(
          professional_license_id: ce.professional_license_id,
          hours: ce.hours,
          cost_cents: ce.remaining_cost,
          skip_event_defaults: true
        )
      end
      ce.update!(hours: 0, cost_cents: ce.allocations_sum)
    end

    # Fold a carried live record's hours, cost, and payments back into the stub it
    # was split from, then drop the now-empty carried record.
    def merge_into(stub, ce)
      ce.allocations.each { |allocation| allocation.update!(allocatable: stub) }
      stub.update!(hours: ce.hours, cost_cents: stub.cost_cents.to_i + ce.cost_cents.to_i)
      ce.reload.destroy!
    end

    def destination_ce_for(license_id)
      @destination.continuing_education_registrations.detect { |ce| ce.professional_license_id == license_id }
    end
  end
end
