module AffiliationServices
  # Follows a facilitator-training registration's attendance (ADR-0003 D6e):
  #
  # - Marked attended, each organization linked to the registration gets a facilitator
  #   affiliation tied to it and dated to the training's first day (an on-demand
  #   training's: the day they're marked attended). A row reconciliation ended for this
  #   training is reopened; a row left on the registration this one was transferred
  #   from moves here. An org linked later gets its row from the linking itself.
  # - Taken out of attended, every facilitator affiliation tied to this registration
  #   is deleted, as is an open one left on the registration it was transferred from
  #   at an organization this one links — unless another attended training there ran
  #   while it was open, which then takes it over. A row marking attended reopened,
  #   or one they held before that the attendance import tied here, stays open.
  class FollowAttendance
    COMMENT_TOPIC = "Attendance".freeze
    # Topic of the note the retired reconcile page left on a row it ended.
    RECONCILIATION_TOPIC = "Reconciliation".freeze
    HELD_TOPIC = "Already a facilitator".freeze

    def self.call(registration:) = new(registration:).call

    def self.note_start(affiliation)
      affiliation.comments.create_as_system!(
        topic: COMMENT_TOPIC,
        body: "Starts #{format_date(affiliation.start_date)}: marked attended at #{affiliation.event_registration.event.title}."
      )
    end

    def self.note_held(affiliation, since:)
      affiliation.comments.create_as_system!(
        topic: HELD_TOPIC,
        body: "Already a facilitator here#{" (since #{format_date(since)})" if since}. Importing attendance for " \
              "#{affiliation.event_registration.event.title} linked this to that training and changed the start date " \
              "to #{format_date(affiliation.start_date)}."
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
      rows = @registration.registrant.affiliations.facilitators.where(organization: organization)
        .where.not(end_date: nil).includes(:comments).select { |affiliation| ended_by_reconciliation_here?(affiliation) }
      rows.each do |affiliation|
        affiliation.update!(end_date: nil, inactive: false)
        affiliation.comments.create_as_system!(topic: COMMENT_TOPIC, body: reopen_note)
      end
      rows.any?
    end

    # Ended where the retired reconcile page ended rows for this training: the day before it, never before the row's start.
    def ended_by_reconciliation_here?(affiliation)
      return false unless affiliation.comments.any? { |comment| comment.topic == RECONCILIATION_TOPIC }

      affiliation.end_date == [ (@event.starts_on || Date.current) - 1.day, affiliation.start_date ].compact.max
    end

    def reopen_note = "Reopened: marked attended at #{@event.title}."

    def take_back
      (Affiliation.facilitators.where(event_registration_id: @registration.id).includes(:comments).to_a + left_on_base.to_a)
        .each { |affiliation| release_held(affiliation) || hand_over(affiliation) || affiliation.destroy! }
    end

    def release_held(affiliation)
      return false unless affiliation.comments.any? { |comment| comment.topic == HELD_TOPIC }

      affiliation.update!(event_registration: nil)
      affiliation.comments.create_as_system!(
        topic: COMMENT_TOPIC,
        body: "Kept: they were already a facilitator here before #{@event.title}, so taking back their attendance " \
              "didn't remove this. It's no longer linked to that training. The start date may still show the training's date."
      )
    end

    # Another attended training there, run while this row was open, was skipped only
    # because this row existed — so the row becomes that training's.
    def hand_over(affiliation)
      other = attended_while_open(affiliation)
      return false unless other

      starts_on = other.event.facilitator_start_on(marked_attended_on: affiliation.start_date)
      affiliation.update!(event_registration: other, start_date: starts_on)
      affiliation.comments.create_as_system!(
        topic: COMMENT_TOPIC,
        body: "Moved to #{other.event.title} (starting #{self.class.format_date(starts_on)}): " \
              "no longer marked attended at #{@event.title}."
      )
    end

    def attended_while_open(affiliation)
      @registration.registrant.event_registrations.attended
        .where.not(id: [ @registration.id, affiliation.event_registration_id ])
        .joins(:event).where(events: { facilitator_training: true })
        .joins(:event_registration_organizations)
        .where(event_registration_organizations: { organization_id: affiliation.organization_id })
        .includes(:event).to_a
        .select { |registration| ran_while_open?(registration.event, affiliation) }
        .min_by { |registration| registration.event.starts_on }
    end

    def ran_while_open?(event, affiliation)
      return false unless event.starts_on && affiliation.start_date

      (event.ends_on || event.starts_on) >= affiliation.start_date &&
        (affiliation.end_date.nil? || event.starts_on <= affiliation.end_date)
    end

    # The rows adopt_base_rows would have taken over.
    def left_on_base
      base_id = @registration.transferred_from_registration_id
      return Affiliation.none unless base_id

      Affiliation.facilitators.where(event_registration_id: base_id, end_date: nil, inactive: false,
                                     organization_id: @registration.organizations.select(:id))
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
  end
end
