class EventMailer < ApplicationMailer
  HOLIDAY_CLOSURE_LAST_DAY = Date.new(2027, 1, 3)

  # `duplicate:` marks a resubmission merged into an existing registration; its
  # `changes_message` lists what that resubmission changed (see ResubmissionChanges).
  def event_registration_confirmation(event_registration, duplicate: false, changes_message: nil)
    @event_registration = event_registration
    @event = event_registration.event.decorate
    @person = event_registration.registrant
    @duplicate = duplicate
    changes = EventRegistrationServices::ResubmissionChanges.from_message(changes_message)
    @change_notes = changes.notes

    @notification_type = "Event registration confirmation"

    @time_zone = recipient_time_zone(@person)
    @organization_name = Setting.app_organization_name
    @organization_website = Setting.organization_website.presence || root_url
    set_on_demand_details if @event.on_demand_facilitator_training?

    mail(
      to: @person.preferred_email,
      from: self.class.sender(Setting.no_reply_email),
      reply_to: Setting.programs_email,
      subject: confirmation_subject(changes)
    )
  end

  def bulk_payment_confirmation(form_submission)
    @submission = form_submission
    @person = form_submission.person
    @event = form_submission.event&.decorate
    @answers = form_submission.answers_by_identifier
    @attendees = form_submission.bulk_payment_attendees
    # Expected total (event cost × attendee count), shown even before a payment
    # record lands. Mirrors the ticket page; omitted when there's no event/cost.
    @total_cents = form_submission.event && form_submission.bulk_payment_amount_cents(form_submission.event)

    @notification_type = "Bulk payment confirmation"

    # Like the registration confirmation, the payer is sent to their ticket (which
    # carries the event details + a "View submission" link). Bulk payments always
    # have an event; guard anyway so an event-less submission just omits the link.
    @ticket_url = bulk_payment_ticket_url(@submission.slug) if @submission.event.present? && @submission.slug.present?
    # Itemized invoice for this payment — public to the payer (no account) for
    # bulk-payment submissions, same as their ticket. Returns to the ticket page.
    @invoice_url = event_invoice_url(@submission.event, submission_id: @submission.id, return_to: "bulk_payment_ticket") if @submission.event.present?
    @organization_name = Setting.app_organization_name

    mail(
      to: @person.preferred_email,
      from: self.class.sender(Setting.no_reply_email),
      reply_to: Setting.programs_email,
      subject: "AWBW Portal: Payment submission received for #{@event&.title}"
    )
  end

  def event_registration_reminder(event_registration, custom_message: nil, custom_subject: nil, hide_event_card: false, hide_ticket_button: false, hide_ce_deadlines: false, linked_callout: nil, linked_resource: nil, preview: false)
    @event_registration = event_registration
    @event = event_registration.event.decorate
    @person = event_registration.registrant
    @custom_message = custom_message.presence
    @custom_subject = custom_subject.presence
    # When true, the grey event-details card is dropped from the email — the admin
    # chose to send a plainer message on the bulk-reminder page.
    @hide_event_card = hide_event_card
    # When true, the "View ticket" button (and its lead-in line) is dropped — the
    # admin chose a plain informational email with no link to the registrant's ticket.
    @hide_ticket_button = hide_ticket_button
    @hide_ce_deadlines = hide_ce_deadlines
    # When true, the HTML body always renders the custom-message container (even
    # when blank) with hooks the on-page preview's Stimulus controller fills in
    # live. Never set on a real send.
    @preview = preview
    # Optional button straight to one of the ticket's callouts (or one resource on
    # it), personalized per registrant. See #reminder_callout_link.
    @callout_link_label, @callout_link_url = reminder_callout_link(event_registration, linked_callout, linked_resource)

    @notification_type = "Event registration reminder"

    @time_zone = recipient_time_zone(@person)
    @organization_name = Setting.app_organization_name
    @organization_website = Setting.organization_website.presence || root_url

    # Admins can override the subject from the bulk-reminder page; fall back to
    # the standard portal subject when they left it blank. Shared with the compose
    # page's pre-fill so the preview and the delivered email can't drift apart.
    mail(
      to: @person.preferred_email,
      from: self.class.sender(Setting.no_reply_email),
      reply_to: Setting.programs_email,
      subject: @custom_subject || @event.default_reminder_subject(time_zone: @time_zone)
    )
  end

  # Single admin summary sent once per bulk-reminder send: how many registrants
  # were emailed, who they were, and a copy of the reminder content. The roster
  # is passed as "Name <email>" labels (not records), so the job that delivers
  # this needs no extra lookups. The per-recipient reminders are tracked
  # notifications; this is just an at-a-glance heads-up for the team.
  def event_registration_reminder_fyi(event, recipient_labels, custom_message: nil, hide_event_card: false, hide_ticket_button: false, callout_link_label: nil)
    @event = event.decorate
    # Mirror what registrants received: name the callout the button opened.
    @callout_link_label = callout_link_label.presence
    @recipient_labels = Array(recipient_labels)
    @custom_message = custom_message.presence
    # Mirror what registrants received: drop the card from the admin copy too.
    @hide_event_card = hide_event_card
    # Mirror what registrants received: note the ticket link only when it was sent.
    @hide_ticket_button = hide_ticket_button
    @notification_type = "Event registration reminder"
    @time_zone = FALLBACK_TIME_ZONE
    @organization_name = Setting.app_organization_name

    count = @recipient_labels.size
    mail(
      to: Setting.programs_email,
      from: self.class.sender(Setting.no_reply_email),
      reply_to: Setting.programs_email,
      subject: "AWBW Portal: [FYI] Reminder sent to #{count} registrant#{'s' if count != 1} for #{@event.title}"
    )
  end

  def event_registration_cancelled(event_registration)
    @event_registration = event_registration
    @event = event_registration.event.decorate
    @person = event_registration.registrant

    @notification_type = "Event registration cancellation"

    @time_zone = recipient_time_zone(@person)
    @event_url = event_url(@event, reg: @event_registration.slug)
    @organization_name = Setting.app_organization_name

    mail(
      to: @person.preferred_email,
      from: self.class.sender(Setting.no_reply_email),
      reply_to: Setting.programs_email,
      subject: "AWBW Portal: #{@event_registration.registration_subject_noun.capitalize} cancelled for #{@event.title}"
    )
  end

  private

  def set_on_demand_details
    @on_demand_training = true
    @show_holiday_closure = Event.program_today <= HOLIDAY_CLOSURE_LAST_DAY
    contact = Setting.on_demand_contact
    @contact_name = contact&.first_name
    @contact_email = contact&.preferred_email || Setting.trainings_email
  end

  # [label, url] for the reminder's callout button, or nil when there isn't one.
  # The url is the per-registrant redirect (Events::CalloutsController#go), which
  # resolves the destination at click time. A real send only includes the button
  # when the ticket currently shows this card to the registrant, so nobody gets a
  # button that just bounces to their ticket; the compose-page preview always
  # shows it, since it's previewing the admin's choice, not one registrant's gates.
  def reminder_callout_link(registration, callout, resource)
    return unless callout && registration.persisted? && registration.slug.present?

    link = RegistrantCalloutLink.new(registration, callout, resource:)
    return unless @preview || link.path

    [ link.label, registration_callout_link_url(registration.slug, callout, resource_id: resource&.id) ]
  end

  def confirmation_subject(changes)
    noun = @event_registration.registration_subject_noun
    return "AWBW Portal: #{noun.capitalize} received for #{@event.title}" unless @duplicate

    "AWBW Portal: DUPLICATE #{noun} received for #{@event.title}#{changes.subject_suffix}"
  end
end
