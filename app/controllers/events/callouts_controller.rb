module Events
  # Public show pages for a registration ticket's built-in callouts (payment, CE,
  # scholarship, handouts, videoconference, FAQ, certificate).
  # Each is reachable by the registration slug — the slug is the authorization,
  # so no login is required (mirrors the public ticket/invoice pages).
  class CalloutsController < ApplicationController
    include SearchEngineHideable
    # Real registrant pages are public (the slug is the authorization); the
    # sample-ticket previews instead require an admin (authorized in #authorize_callout).
    skip_before_action :authenticate_user!, unless: :sample_preview?
    before_action :noindex!
    before_action :set_event_registration
    before_action :authorize_callout
    before_action :require_callout_access, unless: :sample_preview?
    before_action :set_event
    before_action :require_scholarship_form, only: %i[ scholarship_application submit_scholarship_application ]
    # These pages carry an editable intro (the built-in row's "Callout page text")
    # above the app-controlled content, plus any resources linked to the row.
    before_action :set_builtin_content, only: %i[ payment scholarship certificate videoconference staff ]

    helper_method :sample_preview?

    # The single-resource page previews a PDF in an <object> (object-src). The
    # global policy blocks <object>/<embed> with object_src :none; relax to :self
    # only here, matching ResourcesController#show. The blob streams same-origin
    # via proxy mode, so :self covers it.
    content_security_policy(only: :resource) do |policy|
      policy.object_src :self
    end

    # Payment page: the full allocation ledger with the running balance due, plus
    # the linked documents (the W-9 from the payment callout's resources, and the
    # dynamic invoice/receipt) for paid events.
    def payment
      billing = @event_registration.billing_registration
      return redirect_to registration_payment_path(billing.slug) unless billing == @event_registration

      # The sample preview has no ledger or documents to link (its sentinel slug
      # wouldn't resolve), so it just shows the empty structure.
      @allocations = sample_preview? ? [] : @event_registration.billing_allocations.includes(:source, allocatable: :event).order(:created_at)
      @document_cards = sample_preview? ? [] : payment_document_cards
    end

    # Certificate of completion: the certificate once unlocked, otherwise the
    # pending unlock conditions.
    def certificate
      # The page shows the certificate once unlocked, or the pending unlock
      # conditions until then, so there's nothing to gate here.
      # An admin can upload a full-bleed frame per category that overrides the
      # committed/default one (managed on the certificate-settings page).
      @frame_file = Resource.certificate_frame_file(@event.certificate_category)
      # Signatures come from an admin-managed record (never committed to this
      # public repo) and show on the live facilitator-training certificate only.
      @signature_file = certificate_signature_file if @event.certificate_category == :training
    end

    # CE "Confirmation of Attendance" certificate — a separate document from the
    # completion/training certificate, one per CE registration (i.e. per professional
    # license). Shows once that CE registration's certificate is available, otherwise
    # the pending unlock conditions. The CE administrator's signature comes from its
    # own admin-managed record (never committed to this public repo).
    def ce_certificate
      @ce_registration = ce_certificate_registration
      return redirect_to(registration_ce_path(@event_registration.slug)) unless @ce_registration
      @signature_file = Resource.ce_certificate_signature_file
      @frame_file = Resource.ce_certificate_frame_file
    end

    # Scholarship status: the award (amount, funder, criteria, tasks) once a
    # scholarship exists, or a pending state while it is only requested. Nothing
    # to show when neither requested nor received.
    def scholarship
      # A transferred-in recipient's award lives on the source registration, so
      # resolve through the transfer and still show the callout here. (#1944)
      unless @event_registration.scholarship_requested? || @event_registration.scholarship_recipient?
        redirect_to registration_ticket_path(@event_registration.slug)
        return
      end

      @scholarships = @event_registration.effective_scholarships
      @scholarship = @scholarships.first
      answers_registration = @event_registration.form_answers_registration
      @form_answers_registration = answers_registration if answers_registration.slug.present? && answers_registration.registration_form_submitted?
      @scholarship_form = @event.scholarship_form
      @scholarship_application_completed = @event_registration.scholarship_application_completed?

      # The recipients survey, delivered here once the recipient has signed their
      # agreement (and any drip date has passed).
      @recipient_survey_link = @event.recipient_survey_form_link
      @recipient_survey_available = @recipient_survey_link.present? && @event_registration.recipient_survey_available?
      if @recipient_survey_available
        @recipient_survey_submission = FormSubmission.find_by(person: @event_registration.registrant,
          event: @event, form: @recipient_survey_link.form)
        @recipient_survey_completed_anonymously = anonymously_completed_form_ids(@recipient_survey_link.form).any?
        @recipient_survey_editing = !@recipient_survey_completed_anonymously &&
          (@recipient_survey_submission.nil? || params[:edit].to_i == @recipient_survey_link.form_id)
      end
    end

    def scholarship_application
      load_scholarship_application
    end

    def submit_scholarship_application
      load_scholarship_application
      form_params = OutsideUsaState.form_field_answers(params, :callout_form)
      @field_errors = FormAnswerValidator.call(@form_fields, form_params)
      if @field_errors.any?
        flash.now[:alert] = "Your application is not complete yet. Please check for any errors or missing information."
        render :scholarship_application, status: :unprocessable_content
        return
      end

      service = EventRegistrationServices::CalloutFormSubmission.call(
        registration: @event_registration, callout: nil, form: @scholarship_form, form_params:
      )
      @event_registration.update!(scholarship_requested: true) unless @event_registration.scholarship_requested?
      NotificationMailer.callout_form_submitted_fyi(service.submission, updated: service.edited?).deliver_later

      redirect_to registration_scholarship_path(@event_registration.slug),
                  notice: "Thanks — your scholarship application has been submitted."
    end

    # The Agree button (agreement=yes) records an "accepted" response.
    def sign_agreement
      scholarship = responding_scholarship
      unless scholarship
        redirect_to registration_scholarship_path(@event_registration.slug)
        return
      end

      if params[:agreement] == "yes"
        newly_accepted = !scholarship.agreement_signed?
        scholarship.accept_agreement!(by: "recipient")
        if newly_accepted
          ScholarshipMailer.accepted_fyi(scholarship).deliver_later
          ScholarshipMailer.accepted_confirmation(scholarship).deliver_later
        end
        redirect_to registration_scholarship_path(@event_registration.slug), notice: "Thanks — your agreement has been recorded."
      else
        redirect_to registration_scholarship_path(@event_registration.slug), alert: "Something went wrong recording your agreement. Please try again."
      end
    end

    # Record the recipient's decline (drops the award from all totals). A repeat
    # decline is a no-op.
    def decline_agreement
      scholarship = responding_scholarship
      unless scholarship
        redirect_to registration_scholarship_path(@event_registration.slug)
        return
      end

      if scholarship.agreement_declined?
        redirect_to registration_scholarship_path(@event_registration.slug), notice: "You've already declined this scholarship. Contact us if you'd like to reconsider."
        return
      end

      scholarship.decline_agreement!(params[:decline_reason].to_s.strip)
      ScholarshipMailer.declined_fyi(scholarship).deliver_later

      redirect_to registration_scholarship_path(@event_registration.slug), notice: "Thanks for letting us know — the team will follow up with you."
    end

    # The recipient asking for additional support instead of accepting/declining.
    # The award stays live; we record the amount they can contribute and notify the
    # trainings team so they can revisit the award. A repeat request just updates.
    def request_scholarship_support
      scholarship = responding_scholarship
      unless scholarship
        redirect_to registration_scholarship_path(@event_registration.slug)
        return
      end

      contribution_cents = parse_contribution_cents(params[:contribution_amount])
      unless contribution_cents
        redirect_to registration_scholarship_path(@event_registration.slug),
          alert: "Please enter the amount you or your employer can contribute."
        return
      end

      scholarship.request_additional_support!(contribution_cents:, reason: params[:support_reason].to_s.strip.presence)
      ScholarshipMailer.additional_support_requested_fyi(scholarship).deliver_later

      redirect_to registration_scholarship_path(@event_registration.slug),
        notice: "Thanks — we've shared your request with the team and will follow up about your award."
    end

    # CE hours status: hours, amount owed, and license number. The heading and the
    # requirements copy live on the materialized ce_hours callout row now.
    def ce
      @ce_callout = @event.registration_ticket_callouts.find_by(builtin_key: "ce_hours")
      @ce_form = RegistrantCeForm.new(@event_registration)
      @builtin_resource_cards = resource_cards_for(@ce_callout, icon: "fa-solid fa-file-lines", return_to: "ce_hours")
      @ce_signature_file = Resource.ce_certificate_signature_file
      @ce_frame_file = Resource.ce_certificate_frame_file
      # The CE callout's post-training form renders inline here, in the same card as
      # every other callout form. Open to fill until submitted (or while editing).
      @ce_form_editing = @ce_form.present? && !@ce_form.completed_anonymously? &&
        (@ce_form.submission.nil? || params[:edit].to_i == @ce_form.form.id)
      case params[:checkout]
      when "success"
        flash.now[:notice] = "Your CE payment was successful."
      when "cancelled"
        flash.now[:alert] = "CE payment was cancelled. You can try again whenever you're ready."
      end
    end

    # Pay the CE balance via Stripe Checkout.
    def pay_ce
      ce_registration = @event_registration.continuing_education_registrations.first
      unless ce_registration&.remaining_cost&.positive?
        redirect_to registration_ce_path(@event_registration.slug), alert: "No CE payment is due."
        return
      end

      redirect_to_ce_stripe_checkout(ce_registration)
    end

    # Public license entry from the CE callout (type, number, issuing state, and
    # expiry). Edits the license on the registrant's (first) CE registration in
    # place, mirrors the number onto the registration's form answer, then returns to
    # the callout. Plain full-page POST — no Turbo. Shares
    # ContinuingEducationRegistration#assign_license with the admin edit page.
    def update_ce_license
      ce_registration = @event_registration.continuing_education_registrations.first
      return redirect_to(registration_ce_path(@event_registration.slug)) unless ce_registration

      # Once the certificate is issued the license is the credential it was issued
      # under — frozen here. Admins can still correct it on the admin CE edit page.
      if ce_registration.certificate_sent_at.present?
        return redirect_to registration_ce_path(@event_registration.slug),
          alert: "Your CE certificate has been issued, so the license can no longer be changed here. Contact us if it needs correcting."
      end

      ce_registration.assign_license(number: params[:license_number], kind: params[:license_kind],
                                     issuing_state: OutsideUsaState.pick(params[:license_issuing_state], params[:license_issuing_state_outside_usa]),
                                     issuing_country: params[:license_issuing_country], expires_on: params[:license_expires_on])
      ce_registration.save!
      # assign_license already normalized the number; mirror the saved value rather
      # than re-stripping the raw param.
      record_ce_license_answer(ce_registration.professional_license.number)

      redirect_to registration_ce_path(@event_registration.slug), notice: "License saved."
    rescue ActiveRecord::RecordInvalid
      redirect_to registration_ce_path(@event_registration.slug), alert: "We couldn't save that license."
    end

    # Public CE opt-in from the callout: a registrant who didn't ask for credit at
    # registration can request it here. Sets the flag and creates the CE
    # registration (against a placeholder license; the number is entered next).
    def request_ce
      return redirect_to(registration_ce_path(@event_registration.slug)) unless @event.ce_eligible?

      unless @event_registration.continuing_education_registrations.exists?
        license = ProfessionalLicense.find_or_create_for(person: @event_registration.registrant)
        @event_registration.continuing_education_registrations.create!(professional_license: license)
      end

      redirect_to registration_ce_path(@event_registration.slug), notice: "Continuing education credit requested."
    end

    # Record the registrant signing in from their CE callout. Self-service and
    # public (no login), so created_by stays nil — only staff edits are attributed.
    # Gated on CE being paid in full and the day's sign-in window being open; a
    # second sign-in while already signed in is a no-op.
    def sign_in_ce
      return redirect_to(registration_ce_path(@event_registration.slug)) if sample_preview?
      unless attendance_enabled?
        return redirect_to registration_ce_path(@event_registration.slug), alert: "Signing in isn't available yet."
      end
      if @event_registration.signed_in?
        return redirect_to registration_ce_path(@event_registration.slug, anchor: "attendance"), notice: "You're already signed in."
      end
      unless @event.attendance_sign_in_open?
        return redirect_to registration_ce_path(@event_registration.slug, anchor: "attendance"), alert: sign_in_closed_alert
      end

      entry = @event_registration.event_attendance_time_entries.create!(signed_in_at: Time.current)
      redirect_to registration_ce_path(@event_registration.slug, anchor: "attendance"),
        notice: "Signed in at #{local_time(entry.signed_in_at)}."
    rescue ActiveRecord::RecordInvalid => e
      redirect_to registration_ce_path(@event_registration.slug, anchor: "attendance"),
        alert: e.record.errors.full_messages.to_sentence
    end

    # Close an open attendance entry. Not windowed by the training day — a forgotten
    # sign-out can be recorded any time until the event's timesheet closes. Two cases: today's entry (stamped now) and the catch-up button for
    # a day the registrant left open (stamped that day's scheduled end) — see
    # #sign_out_target.
    def sign_out_ce
      return redirect_to(registration_ce_path(@event_registration.slug)) if sample_preview?
      return redirect_to(registration_ce_path(@event_registration.slug, anchor: "attendance"), alert: timesheet_locked_alert) unless @event.ce_timesheet_open?

      entry, signed_out_at = sign_out_target
      unless entry
        return redirect_to registration_ce_path(@event_registration.slug, anchor: "attendance"), alert: "You're not signed in."
      end

      entry.update!(signed_out_at: signed_out_at)
      redirect_to registration_ce_path(@event_registration.slug, anchor: "attendance"), notice: sign_out_notice(entry)
    rescue ActiveRecord::RecordInvalid => e
      redirect_to registration_ce_path(@event_registration.slug, anchor: "attendance"),
        alert: e.record.errors.full_messages.to_sentence
    end

    # The registrant editing their own sign-in/out times for one training day. The
    # buttons above are only a shortcut for stamping "now" — the times themselves stay
    # editable, so someone who arrived before signing in, or never tapped the buttons
    # at all, can write the day up afterwards. Not windowed by the training day — the
    # point is to fix a day after it's over — only by the event's timesheet window.
    # Left unattributed, like the buttons.
    def update_ce_attendance
      return redirect_to(registration_ce_path(@event_registration.slug), status: :see_other) if sample_preview?
      unless attendance_enabled?
        return redirect_to registration_ce_path(@event_registration.slug), alert: "Editing your times isn't available yet.", status: :see_other
      end
      return redirect_to(registration_ce_path(@event_registration.slug, anchor: "attendance"), alert: timesheet_locked_alert, status: :see_other) unless @event.ce_timesheet_open?

      date = AttendanceDayRows.date_from(params[:date])
      return head :unprocessable_content unless date

      rows = AttendanceDayRows.new(params, date)
      EventAttendanceEntriesUpdate.new(@event_registration, rows.entry_attributes, editor: nil).save!
      redirect_to registration_ce_path(@event_registration.slug, anchor: "attendance"),
        notice: "Your times for #{date.strftime("%a, %b %-d")} were saved.", status: :see_other
    rescue ActiveRecord::RecordInvalid => e
      flash[:alert] = error_sentence(e.record)
      # Hand the typed times back so a rejected save doesn't cost the registrant what
      # they entered; the day reopens in edit mode prefilled with them.
      flash[:attendance_rows] = rows.submitted
      # ce_id names which licence's sheet was open, so the editor reopens on that one
      # rather than on every sheet at once.
      redirect_to registration_ce_path(@event_registration.slug, edit: date.iso8601,
        ce_id: params[:ce_id].presence, anchor: "attendance"), status: :see_other
    end

    # Handouts page: callout-card links to the training worksheet/handout
    # resources, in display order, each opening its own registrant resource page
    # (PDF preview + download, with a back-to-handouts eyebrow). Cards read their
    # subtitle from the materialized handouts callout's join rows.
    def handouts
      return redirect_to registration_ticket_path(@event_registration.slug) unless builtin_published?("handouts")
      callout = @event.registration_ticket_callouts.find_by(builtin_key: "handouts")
      @builtin_intro = callout&.description.presence
      @handout_cards = resource_cards_for(callout, icon: "fa-solid fa-file-pdf", return_to: "handouts")
    end

    # The per-registrant landing link a bulk email's "open this callout" button
    # points at: sends the registrant to the callout's page (or one resource on
    # it) exactly as their ticket card would, resolved now so drip dates and gates
    # reflect click time. Anything the ticket wouldn't show them — an unpublished
    # or gated card, a resource no longer on the callout — falls back to the ticket.
    def go
      callout = @event.registration_ticket_callouts.find_by(id: params[:callout_id])
      resource = Resource.find_by(id: params[:resource_id]) if params[:resource_id].present?
      path = callout && RegistrantCalloutLink.new(@event_registration, callout, resource:).path

      redirect_to(path || registration_ticket_path(@event_registration.slug))
    end

    # Registrant-facing page for a single Resource, shown in the shared callout
    # chrome: the PDF first-page preview and a download button. Reached from the
    # handouts/forms callouts so a registrant views a document without leaving the
    # ticket context. The page content shown under the title comes from the join
    # row on the callout the registrant arrived from.
    def resource
      @resource = Resource.find(params[:resource_id]).decorate
      @resource_page_content = origin_callout_link&.page_content.presence
    end

    # Videoconference page: the join link and add-to-calendar options.
    def videoconference
      @event = @event_registration.event.decorate
    end

    # "Your event team" roster: the event's staff as the same flip-cards the admin
    # staff page shows (shared _staff_cards partial). Reachable only when the
    # built-in is published; the admin sample preview bypasses that gate.
    def staff
      return redirect_to(registration_ticket_path(@event_registration.slug)) unless sample_preview? || builtin_published?("staff")

      @event = @event.decorate
      @event_staffs = @event.event_staffs
        .includes(person: [ :sectors, :professional_licenses, { categorizable_items: { category: :category_type } }, { avatar_attachment: :blob }, { affiliations: :organization } ])
        .ordered_by_name
    end

    # FAQ for the training, with a folded-in contact link. Only reachable when
    # the event shows the FAQ callout. Renders the editable FAQ callout copy (the
    # admin edits it like every other callout, using the <toggle> syntax for each
    # question). The default questions are hydrated onto the row when it's
    # materialized (seeded from BuiltinCallouts.faq_html), so a blanked
    # description shows blank.
    def faq
      return redirect_to(registration_ticket_path(@event_registration.slug)) unless builtin_published?("faq")
      callout = @event.registration_ticket_callouts.find_by(builtin_key: "faq")
      @faq_content = callout&.description
    end

    # A callout that delivers one or more forms inline: each linked form drips on
    # its own date, is filled here, and shows its answers on return. The reg slug
    # is the authorization. Forms already submitted collapse to a completed toggle.
    def callout
      @callout = @event.registration_ticket_callouts.find(params[:callout_id])
      return redirect_to registration_ticket_path(@event_registration.slug) if @callout.hidden? || !@callout.delivers_form?
      # The CE callout's form is a post-training step delivered inline on the CE page.
      return redirect_to callout_form_landing(@callout, nil) if @callout.ce_config?
      # The scholarship callout delivers the recipients survey inline on its own
      # page (gated on agreement + tasks), not the generic callout-forms page.
      return redirect_to registration_scholarship_path(@event_registration.slug) if @callout.builtin_key == "scholarship"

      @callout_forms = @callout.registration_ticket_callout_forms.includes(:form)
      @resource_cards = @callout.decorate.resource_cards(registrant_slug: @event_registration.slug, return_to: "callout_form")
      @submissions = callout_submissions
      @anonymously_completed_form_ids = anonymously_completed_form_ids(@callout.forms)
      @editing_form_id = params[:edit].to_i if params[:edit].present?
    end

    def submit_callout
      @callout = @event.registration_ticket_callouts.find(params[:callout_id])
      callout_form = @callout.registration_ticket_callout_forms.find_by(form_id: params[:form_id])
      form = callout_form&.form
      if @callout.hidden? || callout_form.nil? || callout_form.dripping? || recipient_survey_locked?
        redirect_to callout_form_landing(@callout, callout_form)
        return
      end
      return redirect_to registration_ce_path(@event_registration.slug) if ce_form_locked?(@callout)

      Current.source = "ticket_callout"
      service = EventRegistrationServices::CalloutFormSubmission.call(
        registration: @event_registration, callout: @callout, form: form,
        form_params: callout_form_params
      )
      if service.already_completed?
        redirect_to callout_form_landing(@callout, callout_form), notice: "You've already submitted this form."
        return
      end
      if service.incomplete?
        redirect_to callout_form_landing(@callout, callout_form), alert: "Please answer every required question."
        return
      end
      # A profile write-through (anonymity / name questions) is Ahoy-tracked, and
      # staff get a heads-up on the submission. The CE callout runs its own flow, so
      # it opts out of the FYI.
      track_profile_changes(service.profile_changes, service.submission)
      NotificationMailer.callout_form_submitted_fyi(service.submission, updated: service.edited?).deliver_later unless @callout.ce_config?

      redirect_to callout_form_landing(@callout, callout_form),
                  notice: "Thanks! Your responses have been submitted."
    end

    private

    # The award a recipient's Agree / Decline / Request support answers: the one the
    # form names, from this ticket's own awards only.
    def responding_scholarship
      scholarships = @event_registration.effective_scholarships
      return scholarships.first if params[:scholarship_id].blank?

      scholarships.find { |scholarship| scholarship.id.to_s == params[:scholarship_id].to_s }
    end

    def require_scholarship_form
      @scholarship_form = @event.scholarship_form
      return if @scholarship_form

      redirect_to registration_scholarship_path(@event_registration.slug),
                  alert: "This event doesn't have a scholarship application form."
    end

    def load_scholarship_application
      @form_fields = @scholarship_form.form_fields.reorder(position: :asc).to_a
      @scholarship_submission = FormSubmission.find_by(
        person: @event_registration.registrant, event: @event, form: @scholarship_form
      )
    end

    # A dollar amount typed into the support-request box ("$1,200", "1200.50") as
    # integer cents. Nil when blank or not a non-negative number, so the action can
    # reject it rather than record a zero-value request from a typo.
    def parse_contribution_cents(raw)
      cleaned = raw.to_s.gsub(/[$,\s]/, "")
      return if cleaned.blank?

      amount = begin
        BigDecimal(cleaned)
      rescue ArgumentError
        nil
      end
      return if amount.nil? || amount.negative?

      (amount * 100).to_i
    end

    # The registrant's submission for each of the callout's forms, keyed by form_id
    # (missing entries mean not yet submitted). Each carries the form's own role.
    def callout_submissions
      forms = @callout.forms.to_a
      FormSubmission.where(person: @event_registration.registrant, event: @event, form: forms)
                    .index_by(&:form_id)
    end

    # The anonymous forms the registrant has completed — they have no submission of
    # their own to show back or edit.
    def anonymously_completed_form_ids(forms)
      FormCompletion.where(person: @event_registration.registrant, event: @event, form: forms).pluck(:form_id).to_set
    end

    # A form on the scholarship callout can't be filled until the recipient has
    # signed their agreement — guards a direct POST past the page gate.
    def recipient_survey_locked?
      @callout.builtin_key == "scholarship" && !@event_registration.recipient_survey_available?
    end

    # Where to send the registrant after landing on / submitting a callout form. The
    # scholarship callout's survey and the CE callout's form live on their own pages;
    # everything else returns to the generic callout-forms page, anchored to the form.
    def callout_form_landing(callout, callout_form)
      return registration_scholarship_path(@event_registration.slug) if callout.builtin_key == "scholarship"
      return registration_ce_path(@event_registration.slug, anchor: "ce-form") if callout.ce_config?
      registration_callout_form_path(@event_registration.slug, callout, anchor: callout_form && "form-#{callout_form.form_id}")
    end

    # The CE callout's form opens on its display date, or, with none, only after the
    # registrant has finished signing out (and is reached from the CE page). Only the
    # CE callout is gated this way; every other callout form follows its own drip date. The sample preview bypasses it so an admin can
    # see the form on the sample ticket.
    def ce_form_locked?(callout)
      callout.ce_config? && !sample_preview? && !RegistrantCeForm.new(@event_registration).available?
    end

    def callout_form_params
      OutsideUsaState.form_field_answers(params, :callout_form)
    end

    # Attendance sign-in/out follows CE payment (unless denied) — it's the CE sign-in sheet. Any-of
    # rather than all-of, matching the callout view: each CE registration that's paid or
    # intends to pay and not denied renders its own sheet, and since they all record the same
    # hours, one such licence is enough to let the registrant write those hours down.
    def attendance_enabled?
      @event_registration.ce_attendance_available?
    end

    def timesheet_locked_alert
      return "Timesheets aren't used for this event." unless @event.ce_timesheets_enabled?
      return "Your timesheet closed on #{helpers.ce_timesheet_time(@event.ce_timesheet_closes_at)}. Please contact the training staff to change your times." if @event.ce_timesheet_closed?

      "Your timesheet opens on #{helpers.ce_timesheet_time(@event.ce_timesheet_opens_at)}."
    end

    def sign_in_closed_alert
      opens_at = @event.next_attendance_sign_in_opens_at
      return "Sign-in is closed for this training." unless opens_at

      "Sign-in opens #{helpers.ce_timesheet_time(opens_at)}."
    end

    # A datetime rendered in the app zone as "9:02 AM", for sign-in/out flash notices.
    def local_time(time)
      helpers.attendance_clock_time(time)
    end

    # Which open entry this sign-out closes, and the time to stamp it with. The
    # catch-up button names an earlier day's entry explicitly (?entry_id) so it can't
    # be confused with today's — it lands on that day's scheduled end rather than now,
    # which would bank every hour since. Anything else closes today's entry at now.
    def sign_out_target
      return [ @event_registration.open_attendance_entry, Time.current ] if params[:entry_id].blank?

      forgotten = @event_registration.forgotten_sign_out_entry
      return [] unless forgotten && forgotten.id.to_s == params[:entry_id].to_s

      [ forgotten, @event_registration.forgotten_sign_out_at(forgotten) ]
    end

    # Name the day when the sign-out isn't for today, so a catch-up close reads as
    # what it is rather than looking like a stray time.
    def sign_out_notice(entry)
      time = local_time(entry.signed_out_at)
      return "Signed out at #{time}." if entry.attendance_date == Time.zone.today

      "Signed out for #{entry.attendance_date.strftime("%a, %b %-d")} at #{time}."
    end

    # One Ahoy event per profile field the survey actually changed.
    def track_profile_changes(changes, submission)
      changes.each do |attribute, (from, to)|
        ahoy.track("profile.#{attribute}", person_id: @event_registration.registrant_id, from: from, to: to,
                                           form_submission_id: submission.id)
      end
    end

    # Whether the event's built-in callout for this key is materialized and
    # published (visible). These public pages gate on that alone now — the admin's
    # published/hidden choice on the row decides whether the page is reachable, so
    # a hidden or not-yet-materialized card can't surface via a stray link.
    def builtin_published?(builtin_key)
      @event.registration_ticket_callouts.exists?(builtin_key: builtin_key, hidden: false)
    end

    # Admin-only preview from the sample ticket. Renders these pages for an
    # unsaved, data-free sample registration instead of a real one looked up by
    # slug, so nothing is ever read from or written to a real registrant.
    def sample_preview?
      params[:sample].present?
    end

    def set_event_registration
      if sample_preview?
        @event = Event.find(params[:id])
        @event_registration = SampleTicketRegistration.new(@event, all_options: true).registration
      else
        @event_registration = EventRegistration.find_by!(slug: params[:slug])
      end
    end

    def authorize_callout
      if sample_preview?
        authorize! @event, to: :dashboard?
      else
        authorize! @event_registration, to: :show_public?
      end
    end

    def require_callout_access
      return if allowed_to?(:access_callouts?, @event_registration)

      redirect_to registration_ticket_path(@event_registration.slug), alert: "This registration is cancelled."
    end

    def set_event
      @event ||= @event_registration.event
    end

    # The editable intro and linked resources for a built-in page, from the
    # materialized callout row for this action's builtin_key. Nil/empty when the
    # event hasn't materialized the card. Payment renders its own document list
    # (W-9 + invoice/receipt) in its Documents section, so it skips the generic
    # resource list here. Resources render as callout cards linking to their own
    # registrant page (PDF preview + download), each returning to this callout —
    # never inline.
    def set_builtin_content
      @builtin_callout = @event.registration_ticket_callouts.find_by(builtin_key: action_name)
      @builtin_intro = @builtin_callout&.description.presence
      callout = @builtin_callout
      callout = nil if action_name == "payment"
      @builtin_resource_cards = resource_cards_for(callout, icon: "fa-solid fa-file-lines", return_to: action_name)
    end

    # The certificate's signature strip: the certificate callout's first linked
    # resource when an admin connected one (attached overrides the default), else
    # the training_signatures role default. Mirrors the payment callout's W-9 resolution.
    def certificate_signature_file
      connected = @builtin_callout&.resources&.first
      return connected.signature_file if connected
      Resource.training_certificate_signatures_file
    end

    # The CE registration this certificate is for. The sample preview has one
    # in-memory CE registration; a real request names it by id, scoped to this
    # registration so the slug alone can't reach another registrant's record.
    def ce_certificate_registration
      scope = @event_registration.continuing_education_registrations
      return scope.first if sample_preview?
      scope.find_by(id: params[:ce_registration_id])
    end

    # This registrant's cards for a callout's linked resources (nil callout → none).
    # Delegates to the shared decorator so every callout surface builds them the
    # same way — subtitle from the materialized join row, linking to the resource
    # page returning to this origin.
    def resource_cards_for(callout, icon:, return_to:)
      return [] unless callout
      callout.decorate.resource_cards(registrant_slug: @event_registration.slug, return_to:, icon:)
    end

    # The join row for @resource on the callout the registrant arrived from
    # (via return_to / callout_id), so the resource page can show that callout's
    # editable page content under the title.
    def origin_callout_link
      origin_callout&.registration_ticket_callout_resources&.find_by(resource_id: @resource.id)
    end

    def origin_callout
      case params[:return_to]
      when "callout"
        @event.registration_ticket_callouts.find_by(id: params[:callout_id])
      when *RegistrationTicketCallout::BUILTIN_KEYS
        @event.registration_ticket_callouts.find_by(builtin_key: params[:return_to])
      end
    end

    # Update form submission if ce record is updated via callout
    def record_ce_license_answer(number)
      form = @event.continuing_education_form
      field = form&.form_fields&.find_by(field_identifier: "ce_license_number")
      return unless field

      submission = form.form_submissions.where(person: @event_registration.registrant, event_id: @event_registration.event_id, role: "continuing_education")
        .order(:created_at).last
      return unless submission

      answer = submission.form_answers.find_or_initialize_by(form_field: field)
      answer.update!(submitted_answer: number.to_s, question_name_when_answered: field.name)
    end

    # The payment page's Documents section as grey callout cards, rendered through
    # the shared card partial like every other callout surface: the invoice, then
    # the payment callout's linked resources (the W-9 by default, each reading its
    # admin-editable subtitle from the materialized join row), and the receipt last
    # since it only unlocks after payment. All are payment-event documents, so
    # nothing renders on a free event — the W-9 is always linked but stays dormant
    # until the event has a cost.
    def payment_document_cards
      return [] unless @event_registration.invoice_available?

      slug = @event_registration.slug
      cards = [ document_card(title: "Invoice", subtitle: "Itemized invoice for this registration",
        icon: "fa-solid fa-file-invoice-dollar", href: registration_invoice_path(slug, return_to: "payment")) ]
      cards += payment_document_resources.map { |link| payment_resource_card(link, slug) }
      cards << receipt_card(slug)
    end

    # The receipt is proof money changed hands, so it links once an actual payment
    # settles the balance in full; until then (balance owing, or a balance cleared
    # only by scholarship/discount) it's a locked card.
    def receipt_card(slug)
      return locked_document_card(title: "Receipt", icon: "fa-solid fa-receipt",
        subtitle: "Available once your payment is received in full") unless @event_registration.receipt_available?
      document_card(title: "Receipt", subtitle: "Paid-in-full receipt for this registration",
        icon: "fa-solid fa-receipt", href: registration_receipt_path(slug, return_to: "payment"))
    end

    # A payment-callout linked resource as a card. AWBW's W-9 is available up front
    # so payers can register us as a vendor before cutting a check; every document
    # links straight through.
    def payment_resource_card(link, slug)
      link.decorate.to_card(registrant_slug: slug, return_to: "payment",
                            icon: "fa-solid fa-file-pdf", color: "gray")
    end

    # The payment callout's linked resource join rows (the W-9 by default). Only
    # reached for a paid registration (the caller gates on invoice_available?).
    # Uses the materialized Payment row's links when present (so admins can
    # add/remove them), else transient links for the W-9 on a payment callout not
    # yet materialized.
    def payment_document_resources
      payment_callout = @event.registration_ticket_callouts.find_by(builtin_key: "payment")
      return payment_callout.registration_ticket_callout_resources.ordered.includes(:resource).to_a if payment_callout
      return [] unless @event.cost_cents.to_i.positive?
      Resource.for_roles(%w[w9]).map { |resource| RegistrationTicketCalloutResource.new(resource:) }
    end

    # A grey document card for a non-resource payment document (the dynamic
    # invoice/receipt). Opens in a new tab, matching the callout-card contract.
    def document_card(title:, subtitle:, icon:, href:)
      BuiltinCalloutCards::Card.new(icon_class: icon, color: "gray", title:, subtitle:,
                                    href:, target: "_blank", trailing_icon: "fa-solid fa-arrow-right")
    end

    # A greyed-out, non-navigating card (no href) for a document that isn't
    # available yet; the payment view renders it as a plain div with a lock icon,
    # and the subtitle names what unlocks it.
    def locked_document_card(title:, subtitle:, icon:)
      BuiltinCalloutCards::Card.new(icon_class: icon, color: "gray", title:, subtitle:,
                                    href: nil, target: nil, trailing_icon: "fa-solid fa-lock")
    end

    def redirect_to_ce_stripe_checkout(ce_registration)
      person = @event_registration.registrant
      amount = ce_registration.remaining_cost
      metadata = stripe_metadata(
        ce_registration_id: ce_registration.id,
        event_registration_id: @event_registration.id,
        event_id: @event.id
      )

      person.set_payment_processor :stripe

      checkout_session = person.payment_processor.checkout(
        mode: "payment",
        metadata: metadata,
        payment_intent_data: {
          metadata: metadata,
          description: "CE Hours: #{@event.title}"
        },
        line_items: [ {
          price_data: {
            currency: "usd",
            product_data: { name: "CE Hours: #{@event.title}" },
            unit_amount: amount
          },
          quantity: 1
        } ],
        success_url: registration_ce_url(@event_registration.slug, checkout: "success"),
        cancel_url: registration_ce_url(@event_registration.slug, checkout: "cancelled")
      )

      @event_registration.update!(checkout_session_id: checkout_session.id)
      redirect_to checkout_session.url, allow_other_host: true, status: :see_other
    end
  end
end
