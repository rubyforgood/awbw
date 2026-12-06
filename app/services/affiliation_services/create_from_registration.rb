module AffiliationServices
  # Creates the affiliations we want whenever a person registers for an event, an
  # admin links an organization to their registration, or a training registration is
  # marked attended:
  #
  #   1. a "job affiliation" titled with the position the person typed on their form —
  #      created at submission or org linking, untitled when a form names the org
  #      without a position (`untitled_job: true`), and
  #   2. a standing "facilitator affiliation" (type facilitator, blank title) — but
  #      ONLY for facilitator-training events (`facilitator_training: true`), and from
  #      a training registration only once it's marked attended (ADR-0003 D6e). Until
  #      then the registration confers nothing: EventRegistration's attendance
  #      callback (FollowAttendance) calls this again for every linked organization,
  #      and linking an org to an already-attended registration creates it here. A
  #      reinstatement submission confers it on arrival; callers pass
  #      `facilitator_training: false` for anything else without a registration. A
  #      non-training registration never gets one — being a facilitator is conferred
  #      by a training, not by any org-linked event. (Manual/historical facilitator
  #      affiliations are created directly, not through this service.)
  #
  # The facilitator affiliation is skipped only when the person already has an
  # active-or-pending facilitator affiliation with the organization. An ended
  # facilitator affiliation does NOT block a new one — a returning facilitator gets
  # a second affiliation with the new start date. A submitted job title of exactly
  # "Facilitator" is treated as no job title, so it can't create a job row carrying
  # the facilitator label.
  #
  # Start dates: the facilitator affiliation begins on the training date itself
  # (that's when they become a facilitator); an on-demand training's starts the day
  # they're marked attended (EventRegistration#facilitator_start_on). The job
  # affiliation has no start date — editors show the day it was added as an estimate.
  #
  # It then points every current affiliation the person holds at the org at the
  # submitted organization address, returning an OrganizationServices::AutofillChange
  # per one it re-pointed so callers can report it.
  class CreateFromRegistration
    # repoint_address: false when organization_address is a fallback (the org's sole
    # address) rather than one the person submitted — it then only fills a blank.
    # untitled_job: true when a form names the org, so they get a job affiliation there even without a position.
    def self.call(person:, organization:, job_title: nil, training_date: nil, organization_address: nil, facilitator_training: true,
                  event_registration: nil, repoint_address: true, untitled_job: false)
      new(person:, organization:, job_title:, training_date:, organization_address:, facilitator_training:, event_registration:,
          repoint_address:, untitled_job:).call
    end

    def initialize(person:, organization:, job_title: nil, training_date: nil, organization_address: nil, facilitator_training: true,
                   event_registration: nil, repoint_address: true, untitled_job: false)
      @person = person
      @organization = organization
      @job_title = job_title.presence&.strip
      @job_title = nil if @job_title == Affiliation::FACILITATOR_LABEL
      @untitled_job = untitled_job
      @training_date = training_date
      @organization_address = organization_address
      @facilitator_training = facilitator_training
      @event_registration = event_registration
      @repoint_address = repoint_address
    end

    def call
      ActiveRecord::Base.transaction do
        create_job_affiliation
        create_facilitator_affiliation if confers_facilitator?
        PointAtAddress.call(person: @person, organization: @organization, address: @organization_address,
                            repoint: @repoint_address)
      end
    end

    private

    def create_job_affiliation
      return create_untitled_job_affiliation unless @job_title
      return if active_or_pending_affiliations_with_title(@job_title).exists?

      untitled = active_or_pending_jobs.find_by(title: nil)
      return untitled.update!(title: @job_title) if untitled

      create_affiliation(Affiliation::TYPE_JOB, @job_title, start_date: nil)
    end

    def create_untitled_job_affiliation
      return unless @untitled_job
      return if active_or_pending_jobs.exists?

      create_affiliation(Affiliation::TYPE_JOB, nil, start_date: nil)
    end

    def create_facilitator_affiliation
      return if active_or_pending_facilitator_affiliations.exists?

      affiliation = create_affiliation(Affiliation::TYPE_FACILITATOR, nil, start_date: facilitator_start_date)
      FollowAttendance.note_start(affiliation) if training_registration?
    end

    def confers_facilitator?
      @facilitator_training && (!training_registration? || @event_registration.attended?)
    end

    def training_registration?
      @facilitator_training && @event_registration&.event&.facilitator_training?
    end

    def create_affiliation(type, title, start_date:)
      @person.affiliations.create!(
        organization: @organization,
        type: type,
        title: title,
        start_date: start_date,
        organization_address: @organization_address,
        event_registration: @event_registration
      )
    end

    def facilitator_start_date
      (training_registration? ? @event_registration.facilitator_start_on : @training_date).presence&.to_date || Event.program_today
    end

    def active_or_pending_jobs
      @person.affiliations.active_or_pending.jobs.where(organization: @organization)
    end

    def active_or_pending_affiliations_with_title(title)
      @person.affiliations.active_or_pending.where(organization: @organization, title: title)
    end

    # Counts pending (future-dated) facilitator affiliations too, so registering for a
    # second upcoming training doesn't mint a duplicate.
    def active_or_pending_facilitator_affiliations
      @person.affiliations.active_or_pending.facilitators.where(organization: @organization)
    end
  end
end
