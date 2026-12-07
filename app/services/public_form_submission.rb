# Records a submission to a standalone, published form filled out at its public
# pretty URL (see PublicFormsController). Unlike event registration there is no
# event or role. A logged-in respondent's submission belongs to their account;
# otherwise the respondent is find-or-created as a Person from the form's
# name/email answers. Only a form set to anonymous (Form#anonymous?) accepts a
# submission without all three, recording it with person: nil — logged in or not.
# Answers persist via FormSubmission#persist_answers.
class PublicFormSubmission
  Result = Struct.new(:success?, :form_submission, :person, :errors, keyword_init: true)

  ROLE = "public".freeze

  IDENTITY_REQUIRED_MESSAGE =
    "This form needs your name and email to complete your submission.".freeze
  ALREADY_SUBMITTED_MESSAGE = "This form was already submitted.".freeze

  def self.call(form:, form_params:, person: nil, event: nil)
    new(form:, form_params:, person:, event:).call
  end

  def initialize(form:, form_params:, person: nil, event: nil)
    @form = form
    @form_params = form_params || {}
    @person = person
    @event = event
  end

  def call
    return submit if identified?

    # No user or source, so an unidentified submission leaves no creator or activity trail.
    Current.set(user: nil, source: nil) { submit }
  end

  private

  def answers_digest
    @answers_digest ||= IdenticalResubmission.digest(@form_params, @event&.id)
  end

  def identified?
    @form.identified_by?(@form_params) || (@person.present? && !@form.anonymous?)
  end

  def submit
    on_file = person_on_file
    ActiveRecord::Base.transaction do
      person = on_file&.lock! || create_person
      return Result.new(success?: false, errors: [ IDENTITY_REQUIRED_MESSAGE ]) if @form.requires_identity? && person.nil?

      resubmitted = IdenticalResubmission.find(person:, form: @form, digest: answers_digest)
      return Result.new(success?: true, form_submission: resubmitted, person: person, errors: []) if resubmitted

      submission = FormSubmission.create!(person: person, form: @form, role: ROLE, event: @event,
                                          metadata: { IdenticalResubmission::DIGEST_KEY => answers_digest })
      # Answers first: the agreement linking core reads the submitted org off
      # them, and a rejected answer (too long, unreadable upload) then aborts
      # before any of the person's own records have been written.
      submission.persist_answers(@form_params, skip_identifiers: [ "confirm_email" ])

      if person
        record_news_subscription(person)
        registration = register_for_on_demand_training(submission)
        capture_organization(submission, registration)
        PersonServices::CaptureFromSubmission.call(person: person, form: @form, form_params: @form_params)
        stamp_scholarship_form_completion(submission)
      end

      OtherResponses::CaptureFromSubmission.call(submission)
      Quotes::CaptureFromSubmission.call(submission)
      send_notifications(submission)

      Current.form_submission_id = submission.id
      Result.new(success?: true, form_submission: submission, person: person, errors: [])
    end
  rescue FormSubmission::UnreadableUpload => e
    Result.new(success?: false, errors: [ e.message ])
  rescue ActiveRecord::ValueTooLong
    Result.new(success?: false, errors: [ "One of your answers is too long. Please shorten it and try again." ])
  rescue ActiveRecord::RecordInvalid => e
    Result.new(success?: false, errors: [ e.message ])
  rescue ActiveRecord::RecordNotUnique => e
    raise unless e.message.include?(Person::NAME_AND_EMAIL_INDEX)

    Result.new(success?: false, errors: [ ALREADY_SUBMITTED_MESSAGE ])
  end

  # A standalone registration-role form is the on-demand agreement (ADR-0002),
  # and submitting it IS registering for the current on-demand facilitator
  # training — so mint that event registration (idempotent via the unique
  # registrant+event index) and stamp the event on the submission. Returns the
  # registration; nil when no current on-demand training exists.
  def register_for_on_demand_training(submission)
    return unless @form.role == "registration"

    event = Event.current_on_demand_facilitator_training
    return unless event

    submission.update!(event: event)
    registration = EventRegistration.find_or_create_by!(event: event, registrant: submission.person)
    registration.update!(status: "registered") if registration.status == "cancelled"
    registration
  end

  # The scholarship survey is a recipient's final step, so submitting it stamps
  # their readiness for the certificate — the same write the scholarship callout
  # makes (EventRegistrationServices::CalloutFormSubmission). Recipient status
  # reads through the transfer chain (scholarship_recipient?, not scholarship?):
  # a transferred-in registration holds no awards of its own, but its registrant
  # still responds to the award from whichever ticket they hold.
  def stamp_scholarship_form_completion(submission)
    return unless @form.role == "recipient_survey" && @event && submission.person

    registration = EventRegistration.find_by(event: @event, registrant: submission.person)
    return unless registration&.scholarship_recipient?
    return if registration.post_survey_completed?

    registration.mark_post_survey_completed!
  end

  # Link + fill the submitted organization. An agreement submission is processed
  # through the same linking core an admin would run (process_agreement_organization);
  # any other role runs the same capture an event registration does, so a job
  # affiliation comes from the typed position either way.
  def capture_organization(submission, registration)
    return process_agreement_organization(submission, registration) if submission.agreement_scenario?

    organization = OrganizationServices::CaptureFromSubmission.call(
      form: @form, form_params: @form_params, person: submission.person, submission: submission
    ).organization
    submission.link_organization!(organization.id) if organization
    organization
  end

  # An agreement submission whose organization name resolves unambiguously is
  # processed on arrival: the linking core confers the standing Facilitator
  # affiliation and writes the answers onto the org's profile — identical to an admin
  # linking it by hand, so the two paths can't drift (ADR-0002). Anything the
  # core would have to guess at is left for an admin on the submission's linking
  # page.
  def process_agreement_organization(submission, registration)
    organization = organization_named(field_value(FormField::ORGANIZATION_NAME_FIELD_IDENTIFIER))
    return unless organization

    result = OrganizationServices::LinkSubmittedOrganization.call(
      person: submission.person,
      organization: organization,
      entry: submission.org_entry,
      scenario: submission.linking_scenario,
      training_date: submission.link_training_date,
      event_registration: registration
    )

    submission.link_organization!(organization.id)
    registration&.link_submitted_organization!(organization, submission: submission, autofill: result.saved)
    organization
  end

  def organization_named(name)
    Organization.find_by(name: name) if name.present?
  end

  def field_value(identifier)
    field = @form.form_fields.find_by(field_identifier: identifier)
    return nil unless field

    @form_params[field.id.to_s]
  end

  # A logged-in respondent is their own Person unless they left their identity
  # incomplete on an anonymous form. Otherwise reuses an existing Person on a
  # first name + last name + email match (the event registration's rule) so a
  # returning respondent isn't duplicated.
  #
  # Matched before the transaction opens, then row-locked as its first statement
  # (see #submit). The rows the submission inserts take a shared lock on the
  # person and CaptureFromSubmission then updates them, so two submissions for one
  # person at once each held the shared lock and waited on the other's — a MySQL
  # deadlock. Locking first queues the second behind the first instead.
  def person_on_file
    return nil unless identified?
    return @person if @person
    return nil unless identity_answered?

    find_matching_person(last_name: field_value("last_name").strip, email: field_value("primary_email").strip.downcase)
  end

  # Nil when the form didn't collect name + email. The rest of the profile
  # (pronouns, secondary email, and so on) is filled by CaptureFromSubmission,
  # which runs for both new and existing people.
  def create_person
    return nil unless identified? && @person.nil? && identity_answered?

    Person.create!(
      first_name: submitted_first_name,
      last_name: field_value("last_name").strip,
      email: field_value("primary_email").strip.downcase,
      email_type: field_value("primary_email_type")&.downcase
    )
  end

  def identity_answered?
    [ submitted_first_name, field_value("last_name"), field_value("primary_email") ].all? { |value| value.to_s.strip.present? }
  end

  def submitted_first_name
    field_value("first_name")&.strip.presence || field_value("legal_first_name")&.strip
  end

  # Accepts the first_name or legal_first_name answer so a respondent who swaps
  # them still matches, as PublicRegistration does.
  def find_matching_person(last_name:, email:)
    PersonMatcher.call(email:, last_name:, first_names: [ field_value("first_name"), field_value("legal_first_name") ])
  end

  # An affirmative communication-consent answer subscribes the person to the
  # News (mailing-list) topic, recording the form as its source.
  def record_news_subscription(person)
    return unless Array(field_value("communication_consent")).any? { |value| value.to_s.strip.present? }

    NewsSubscriptionCapture.call(person: person, source: "#{@form.display_name} (public form)")
  end

  # A confirmation to the submitter and an FYI to the AWBW team, mirroring the
  # event-registration flow.
  def send_notifications(submission)
    # An anonymous submission has no submitter to confirm to; only the team FYI goes out.
    if submission.person
      NotificationServices::CreateNotification.call(
        noticeable: submission,
        person: submission.person,
        kind: :form_submission_confirmation,
        recipient_role: :person,
        recipient_email: submission.person.preferred_email,
        notification_type: 0
      )
    end

    NotificationServices::CreateNotification.call(
      noticeable: submission,
      kind: :form_submission_confirmation_fyi,
      recipient_role: :admin,
      recipient_email: Setting.programs_email,
      notification_type: 0
    )
  end
end
