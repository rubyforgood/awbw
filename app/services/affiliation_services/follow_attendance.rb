module AffiliationServices
  # Follows a facilitator-training registration's attendance (ADR-0003 D6e):
  #
  # - Marked attended, each organization linked to the registration gets a facilitator
  #   affiliation tied to it and dated to the training's first day (an on-demand
  #   training's: the day they're marked attended). A row reconciliation ended for this
  #   training is reopened; a row left on the registration this one was transferred
  #   from moves here. An org linked later gets its row from the linking itself.
  # - Taken out of attended, every facilitator affiliation tied to this registration,
  #   or to the one it was transferred from, is deleted.
  class FollowAttendance
    COMMENT_TOPIC = "Attendance".freeze

    def self.call(registration:) = new(registration:).call

    def self.note_start(affiliation)
      affiliation.comments.create_as_system!(
        topic: COMMENT_TOPIC,
        body: "Starts #{format_date(affiliation.start_date)}: marked attended at #{affiliation.event_registration.event.title}."
      )
    end

    def self.format_date(date) = date.strftime("%b %-d, %Y")

    def initialize(registration:)
      @registration = registration
      @event = registration.event
    end

    def call
      return unless @event&.facilitator_training?

      @registration.attended? ? start : take_back
    end

    private

    def start
      adopt_base_rows
      start_waiting_rows
      @registration.organizations.each do |organization|
        next if reopen_ended_here(organization)

        CreateFromRegistration.call(
          person: @registration.registrant, organization: organization, training_date: @event.starts_on,
          organization_address: address_for(organization), repoint_address: false, event_registration: @registration
        )
      end
    end

    def adopt_base_rows
      base = @registration.transferred_from_registration
      FollowTransfer.call(to: @registration, from: base) if base
    end

    # Hand-entered rows count: reconciliation may have ended one of those for this
    # training too. Returns whether it reopened any.
    def reopen_ended_here(organization)
      reconcile = ReconcilePerson.new(person: @registration.registrant, organization: organization, event: @event,
                                      registration: @registration, include_unowned: true)
      reopens = reconcile.plan.select { |decision| decision.action == :reactivate }
      reopens.each { |decision| reconcile.perform(:reactivate, affiliation: decision.affiliation) }
      reopens.any?
    end

    # A row created at registration, before attendance created them, waits on a later date.
    def start_waiting_rows
      starts_on = @registration.facilitator_start_on
      return unless starts_on

      open_rows.each do |affiliation|
        next unless affiliation.start_date && affiliation.start_date > starts_on

        self.class.note_start(affiliation) if affiliation.update(start_date: starts_on)
      end
    end

    def take_back
      registration_ids = [ @registration.id, @registration.transferred_from_registration_id ].compact
      Affiliation.facilitators.where(event_registration_id: registration_ids).find_each(&:destroy!)
    end

    # The address their current affiliation there already has (the one their
    # submission gave), else the organization's only one.
    def address_for(organization)
      current = @registration.registrant.affiliations.active_or_pending
        .where(organization: organization).where.not(organization_address_id: nil)
        .order(updated_at: :desc).first
      return current.organization_address if current

      addresses = organization.addresses.active
      addresses.first if addresses.count == 1
    end

    def open_rows
      Affiliation.facilitators.where(event_registration_id: @registration.id, end_date: nil, inactive: false).to_a
    end
  end
end
