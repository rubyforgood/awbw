class NotificationMailer < ApplicationMailer
  helper EventHelper

  default to: -> { Setting.programs_email }

  SUBJECT_PREFIX = "AWBW Portal:".freeze
  MEMBERSHIP_BULK_INVOICE_SUBJECT = "#{SUBJECT_PREFIX} Your membership invoice".freeze
  FYI_PREFIX = "#{SUBJECT_PREFIX} [FYI]".freeze
  PROFILE_CHANGE_REVIEWED_SUBJECT = "#{SUBJECT_PREFIX} Update on your change request".freeze
  ACCOUNT_EMAIL_CHANGED_SUBJECT = "#{SUBJECT_PREFIX} Your login email was changed".freeze

  def event_registration_confirmation_fyi(notification)
    @event_registration = notification.noticeable
    @event = @event_registration.event.decorate
    @person = @event_registration.registrant
    @notification_type = "Event registration"

    # Send email to the admin
    mail(
      subject: "#{FYI_PREFIX} New #{@event_registration.registration_subject_noun} by #{@person.full_name} to #{@event.title}"
    )
  end

  def event_registration_duplicate_fyi(notification)
    @event_registration = notification.noticeable
    @event = @event_registration.event.decorate
    @person = @event_registration.registrant
    @resubmitted_at = notification.created_at
    changes = EventRegistrationServices::ResubmissionChanges.from_message(notification.custom_message)
    @change_notes = changes.notes
    @notification_type = "Duplicate event registration"

    mail(
      subject: "#{FYI_PREFIX} DUPLICATE #{@event_registration.registration_subject_noun} by #{@person.full_name} to #{@event.title}#{changes.subject_suffix}"
    )
  end

  # Takes the FormSubmission directly (not a Notification record, unlike the others).
  # `updated:` distinguishes an edit to an existing submission from a first one.
  def callout_form_submitted_fyi(form_submission, updated: false)
    @form_submission = form_submission
    @person = form_submission.person
    @event = form_submission.event
    @form = form_submission.form
    @answers = form_submission.form_answers.order(:id)
    @verb = updated ? "Updated" : "New"
    @submitter = @person&.full_name || "Anonymous"

    mail(subject: "#{FYI_PREFIX} #{@verb} #{@form.name} submission from #{@person&.full_name || "an anonymous respondent"}")
  end

  def event_registration_cancelled_fyi(notification)
    @event_registration = notification.noticeable
    @event = @event_registration.event.decorate
    @person = @event_registration.registrant
    @notification_type = "Event registration cancellation"

    mail(
      subject: "#{FYI_PREFIX} #{@event_registration.registration_subject_noun.capitalize} cancelled by #{@person.full_name} for #{@event.title}"
    )
  end

  def bulk_payment_confirmation_fyi(notification)
    @submission = notification.noticeable
    @person = @submission.person
    @event = @submission.event&.decorate
    @answers = @submission.answers_by_identifier
    @attendees = @submission.bulk_payment_attendees
    @notification_type = "Bulk payment"

    mail(
      subject: "#{FYI_PREFIX} New bulk payment by #{@person.full_name} for #{@event&.title}"
    )
  end

  def idea_submitted(notification)
    @notification = notification
    @noticeable = notification.noticeable.decorate
    @noticeable_klass = @noticeable.object.class
    @recipient_name = notification.person&.first_name.presence || notification.recipient_email
    @time_zone = recipient_time_zone(notification.person)

    mail(
      to: notification.recipient_email,
      subject: "#{SUBJECT_PREFIX} Your #{@noticeable_klass.model_name.human.downcase} has been received"
    )
  end

  def idea_submitted_fyi(notification)
    @notification = notification

    @noticeable   = notification.noticeable.decorate
    @noticeable_klass = @noticeable.object.class

    if @noticeable_klass == User
      @user        = @noticeable.object
    else
      @user        = @noticeable.try(:user) || @noticeable.try(:created_by)
    end

    @attachments = extract_attachments(@noticeable)
    @quotes      = @noticeable.quotes if @noticeable.respond_to?(:quotes)
    @answers     = @noticeable.report_form_field_answers if @noticeable.respond_to?(:report_form_field_answers)

    mail(
      subject: "#{FYI_PREFIX} New #{@noticeable_klass} submission by #{@user.full_name}"
    )
  end

  def story_promoted(notification)
    @story = notification.noticeable.decorate
    @recipient_name = notification.person&.first_name.presence || notification.recipient_email

    mail(
      to: notification.recipient_email,
      subject: "#{SUBJECT_PREFIX} Your story is live on Story Share"
    )
  end

  def story_shared_with_funder(notification)
    @story = notification.noticeable.decorate
    @recipient_name = notification.person&.first_name.presence || notification.recipient_email

    mail(
      to: notification.recipient_email,
      subject: "#{SUBJECT_PREFIX} Your story has been shared with the funder"
    )
  end

  def story_promoted_fyi(notification)
    @story = notification.noticeable.decorate
    @story_idea = @story.story_idea
    @user = @story_idea&.created_by

    mail(
      subject: "#{FYI_PREFIX} Story published: #{@story.title}"
    )
  end

  def workshop_promoted(notification)
    @workshop = notification.noticeable.decorate
    @recipient_name = notification.person&.first_name.presence || notification.recipient_email

    mail(
      to: notification.recipient_email,
      subject: "#{SUBJECT_PREFIX} Your workshop idea has been published"
    )
  end

  def workshop_promoted_fyi(notification)
    @workshop = notification.noticeable.decorate
    @workshop_idea = @workshop.workshop_idea
    @user = @workshop_idea&.created_by

    mail(
      subject: "#{FYI_PREFIX} Workshop idea published: #{@workshop.title}"
    )
  end

  def workshop_variation_promoted(notification)
    @workshop_variation = notification.noticeable.decorate
    @recipient_name = notification.person&.first_name.presence || notification.recipient_email

    mail(
      to: notification.recipient_email,
      subject: "#{SUBJECT_PREFIX} Your workshop variation idea has been published"
    )
  end

  def workshop_variation_promoted_fyi(notification)
    @workshop_variation = notification.noticeable.decorate
    @workshop_variation_idea = @workshop_variation.workshop_variation_idea
    @user = @workshop_variation_idea&.created_by

    mail(
      subject: "#{FYI_PREFIX} Workshop variation idea published: #{@workshop_variation.title}"
    )
  end

  def reset_password_fyi(notification)
    @user = notification.noticeable
    @person = @user.person
    @notification_type = "Password reset"

    # Send email to the admin
    mail(
      subject: "#{FYI_PREFIX} New password reset by #{@user.full_name}"
    )
  end

  def workshop_log_submitted(notification)
    @notification = notification
    @noticeable = notification.noticeable

    if @noticeable.is_a?(User)
      @user = @noticeable
    else
      @user = @noticeable.respond_to?(:created_by) ? @noticeable.created_by : nil
      @report = @noticeable
    end
    @time_zone = recipient_time_zone(notification.person)

    mail(
      to: notification.recipient_email,
      subject: "#{SUBJECT_PREFIX} Your workshop log has been received"
    )
  end

  def workshop_log_submitted_fyi(notification)
    @notification = notification
    @noticeable   = notification.noticeable
    @type = "WorkshopLog"

    if @noticeable.class == User
      @user        = @noticeable
    else
      @report      = @noticeable
      @attachments = extract_attachments(@noticeable)
      @quotes      = @report.quotes if @report.respond_to?(:quotes)
      @user        = @noticeable.respond_to?(:created_by) ? @noticeable.created_by : nil
      @answers     = @report.report_form_field_answers if @report.respond_to?(:report_form_field_answers)
    end

    mail(
      subject: "#{FYI_PREFIX} New WorkshopLog submission by #{@user.full_name}"
    )
  end

  def form_submission_confirmation(notification)
    @submission = notification.noticeable
    @form = @submission.form
    @person = @submission.person
    @time_zone = recipient_time_zone(notification.person || @person)

    mail(
      to: notification.recipient_email,
      subject: "#{SUBJECT_PREFIX} We received your response to #{@form.display_name}"
    )
  end

  # A staff member sent this person the public link to one of the agreement
  # forms (see Form.agreement_forms). The notification carries what was sent: the
  # form name in custom_subject and the public form URL in custom_message.
  def form_link_request(notification)
    @person = notification.noticeable
    @form_name = notification.custom_subject
    @url = notification.custom_message
    @sender = notification.sender

    mail(
      to: notification.recipient_email,
      subject: "#{SUBJECT_PREFIX} Link to complete #{@form_name}"
    )
  end

  def form_submission_confirmation_fyi(notification)
    @submission = notification.noticeable
    @form = @submission.form
    @person = @submission.person
    @answers = @submission.form_answers.includes(:form_field)

    submitter = @person&.full_name || "an anonymous respondent"
    mail(
      subject: "#{FYI_PREFIX} New form submission: #{@form.display_name} by #{submitter}"
    )
  end

  def profile_change_requested_fyi(notification)
    @request = notification.noticeable
    @person = @request.person
    @requester = @request.requested_by

    mail(
      subject: "#{FYI_PREFIX} #{@person.full_name} requested a change to their #{@request.field_label.downcase}"
    )
  end

  def profile_change_requested(notification)
    @request = notification.noticeable
    @person = @request.person

    mail(
      to: notification.recipient_email,
      subject: "#{SUBJECT_PREFIX} We received your change request"
    )
  end

  def profile_change_reviewed(notification)
    @request = notification.noticeable.decorate

    mail(
      to: notification.recipient_email,
      subject: PROFILE_CHANGE_REVIEWED_SUBJECT
    )
  end

  def membership_invoice(notification)
    @membership = notification.noticeable
    @person = notification.person || @membership.person
    @invoice = next_invoice(@membership)
    @invoice_url = @invoice ? membership_invoice_url(@invoice) : person_url(@person)
    @custom_message = notification.custom_message.presence

    mail(
      to: notification.recipient_email,
      subject: MEMBERSHIP_BULK_INVOICE_SUBJECT
    )
  end

  # Security notice sent after a login email change, to both the new address and
  # the one it replaced (so a hijacked account is noticed at the old inbox). The
  # new address is read from the user at send time, so a resend names the current
  # login email.
  def account_email_changed(notification)
    @user = notification.noticeable
    @first_name = @user.person&.first_name.presence || @user.first_name.presence
    @new_email = @user.email
    @sent_to_previous = !notification.recipient_email.to_s.casecmp?(@new_email.to_s)

    mail(
      to: notification.recipient_email,
      subject: ACCOUNT_EMAIL_CHANGED_SUBJECT
    )
  end

  private

  def next_invoice(membership)
    membership.membership_invoices.not_paid_in_full.order(:start_date).first ||
      membership.membership_invoices.order(start_date: :desc).first
  end

  def extract_attachments(noticeable)
    return [] unless noticeable.respond_to?(:primary_asset)

    assets = []
    assets << noticeable.primary_asset if noticeable.primary_asset
    assets.concat(noticeable.gallery_assets) if noticeable.respond_to?(:gallery_assets)
    assets
  end
end
