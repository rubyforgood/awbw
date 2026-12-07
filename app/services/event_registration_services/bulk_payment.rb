module EventRegistrationServices
  class BulkPayment
    Result = Struct.new(:success?, :form_submission, :errors, keyword_init: true)

    def self.call(event:, form:, form_params:, person: nil)
      new(event:, form:, form_params:, person:).call
    end

    def initialize(event:, form:, form_params:, person: nil)
      @event = event
      @form = form
      @form_params = form_params
      @person = person
      @errors = []
    end

    def call
      digest = IdenticalResubmission.digest(@event.id, @form_params)
      ActiveRecord::Base.transaction do
        person = find_or_create_person
        resubmitted = IdenticalResubmission.find(person:, form: @form, digest:)
        return Result.new(success?: true, form_submission: resubmitted, errors: []) if resubmitted

        # Backfill after the phone-contact guard: create_phone_contact should only
        # fire for a phone the payer actually typed, not one we copied from their
        # own profile (which would needlessly rewrite their contact methods).
        create_phone_contact(person) if field_value("phone").present?
        backfill_payer_fields(person)
        submission = create_form_submission(person, digest)
        send_notifications(submission, person)
        Current.form_submission_id = submission.id
        Result.new(success?: true, form_submission: submission, errors: [])
      end
    rescue ActiveRecord::RecordInvalid => e
      Result.new(success?: false, form_submission: nil, errors: [ e.message ])
    end

    private

    # Emails the payer a confirmation and notifies staff with an FYI.
    def send_notifications(submission, person)
      payer_email = person.preferred_email.presence || field_value("primary_email")&.strip
      if payer_email.present?
        NotificationServices::CreateNotification.call(
          noticeable: submission,
          person: person,
          kind: :bulk_payment_confirmation,
          recipient_role: :person,
          recipient_email: payer_email,
          notification_type: 0
        )
      end

      NotificationServices::CreateNotification.call(
        noticeable: submission,
        kind: :bulk_payment_confirmation_fyi,
        recipient_role: :admin,
        recipient_email: Setting.programs_email,
        notification_type: 0
      )
    end

    # Logged-in payers don't see the logged_out_only payer fields, so those keys
    # never reach @form_params and the payer's identity would be missing from the
    # saved form answers. Backfill them from the known person, without clobbering
    # anything that was actually submitted.
    def backfill_payer_fields(person)
      {
        "first_name" => person.first_name,
        "last_name" => person.last_name,
        "primary_email" => person.preferred_email,
        "phone" => person.phone_number,
        "organization_name" => payer_organization_name(person)
      }.each do |key, value|
        next if value.blank?

        field = @form.form_fields.find_by(field_identifier: key)
        next unless field
        next if @form_params[field.id.to_s].present?

        @form_params[field.id.to_s] = value
      end
    end

    # Prefer the org the payer facilitates for, falling back to their most recent
    # active affiliation when they have no facilitator affiliation.
    def payer_organization_name(person)
      (person.program_organization || person.primary_organization)&.name
    end

    def field_value(key)
      field = @form.form_fields.find_by(field_identifier: key)
      return nil unless field
      @form_params[field.id.to_s]
    end

    def find_or_create_person
      return @person if @person

      first_name = field_value("first_name")&.strip
      last_name = field_value("last_name")&.strip
      email = field_value("primary_email")&.strip&.downcase

      person = PersonMatcher.call(email:, last_name:, first_names: [ first_name ])
      return person if person

      Person.create!(
        first_name: first_name,
        last_name: last_name,
        email: email
      )
    end

    # Mirrors PublicRegistration#create_phone_contact. The bulk payment form has
    # no phone-type field, so the payer phone is always stored as personal.
    def create_phone_contact(person)
      phone_value = field_value("phone")&.strip
      return if phone_value.blank?

      existing = person.contact_methods.find_by(kind: :phone, value: phone_value)
      if existing
        existing.update!(contact_type: "personal", primary: true, inactive: false)
        return existing
      end

      person.contact_methods.where(kind: :phone, primary: true).update_all(primary: false, inactive: true)

      person.contact_methods.create!(
        kind: :phone,
        value: phone_value,
        contact_type: "personal",
        primary: true
      )
    end

    def create_form_submission(person, digest)
      submission = FormSubmission.create!(person: person, form: @form, event: @event, role: "bulk_payment",
                                          metadata: { IdenticalResubmission::DIGEST_KEY => digest })
      submission.persist_answers(@form_params)
      OtherResponses::CaptureFromSubmission.call(submission)
      Quotes::CaptureFromSubmission.call(submission)
      submission
    end
  end
end
