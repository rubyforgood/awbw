class EventRegistrationsController < ApplicationController
  include Dedupable

  require "csv"

  SORTABLE_COLUMNS = %w[registrant event created_at].freeze

  # show redirects to slug URL; kept for backwards compatibility
  before_action :set_event_registration, only: [ :show, :edit, :update, :destroy, :update_onboarding, :toggle_certificate_issued, :toggle_ce_certificate_issued, :update_attendance, :toggle_post_survey, :transfer, :process_transfer, :revert_transfer, :update_status_before_transfer ]
  # A transferred-out reg is locked (issue #1944): its inline write endpoints are
  # blocked with a warning rather than silently ignored. The full-form `update` is
  # handled separately (it keeps comments/communications editable).
  before_action -> { Current.source = OrganizationServices::LinkSubmittedOrganization::CHANGE_SOURCE },
                only: %i[select_organization create_organization]
  before_action :block_locked_registration, only: [ :update_onboarding, :toggle_certificate_issued, :toggle_ce_certificate_issued, :update_attendance, :toggle_post_survey ]

  def index
    authorize!
    per_page = params[:number_of_items_per_page].presence || 25
    base_scope = authorized_scope(EventRegistration.all)
    filtered = base_scope.search_by_params(params)
    @event_registrations_count = filtered.size
    @sort = SORTABLE_COLUMNS.include?(params[:sort]) ? params[:sort] : "created_at"
    @sort_direction = params[:direction] == "asc" ? "asc" : "desc"
    filtered = apply_sort(filtered, @sort, @sort_direction)
    registrant_includes = [ :user, { avatar_attachment: :blob } ]
    # The phone/scholarship/payment/CE cells are CSV-only, so preload what they
    # read (per-row queries otherwise) without eager-loading it for the HTML index.
    registrant_includes << :contact_methods if request.format.csv?
    includes = [ { registrant: registrant_includes }, { event: :event_forms } ]
    includes += [ :allocations, :scholarships, { transferred_from_registration: [ :event, :allocations, :scholarships, { continuing_education_registrations: :allocations } ] }, { continuing_education_registrations: [ :professional_license, :allocations ] } ] if request.format.csv?
    filtered = filtered.includes(includes)
    @event_registrations = filtered.paginate(page: params[:page], per_page: per_page)
    @events = Event.order(start_date: :desc)
    @event_years = Event.where.not(start_date: nil).distinct.pluck(Arel.sql("YEAR(start_date)")).sort.reverse
    @organizations = authorized_scope(Organization.all, as: :affiliated).order(:name)
    @filtered_event = Event.find_by(id: params[:event_id]) if params[:event_id].present?
    @selected_registrant = Person.find_by(id: params[:registrant_id]) if params[:registrant_id].present?


    respond_to do |format|
      format.html
      format.csv do
        send_data csv_export(filtered),
                  filename: "event_registrations_#{Time.current.to_fs(:number)}.csv",
                  type: "text/csv",
                  disposition: "attachment"
      end
    end
  end

  def show
    authorize! @event_registration

    if @event_registration.slug.present?
      redirect_to registration_ticket_path(@event_registration.slug), status: :moved_permanently
    else
      redirect_to edit_event_registration_path(@event_registration)
    end
  end

  def new
    @event_registration = EventRegistration.new(event_id: params[:event_id])
    authorize! @event_registration
    set_form_variables
  end

  def edit
    authorize! @event_registration
    set_form_variables
    set_registration_form_submissions

    if @event_registration.checkout_session_id.present? &&
       @event_registration.payment_unresolved.nil? &&
       stripe_session = Stripe::Checkout::Session.retrieve(@event_registration.checkout_session_id)
      @checkout_payment_status = stripe_session.payment_status
    end
  end

  def create
    @event_registration = EventRegistration.new(event_registration_params)
    authorize! @event_registration

    saved = false

    EventRegistration.transaction do
      saved = @event_registration.save
      raise ActiveRecord::Rollback unless saved

      EventRegistrationServices::GrantPortalAccess.call(
        person: @event_registration.registrant,
        by: current_user
      )
    end

    if saved
      redirect_to confirm_event_registration_path(@event_registration, return_to: params[:return_to])
    else
      redirect_after_failed_create(@event_registration.errors.full_messages.to_sentence)
    end
  rescue ActiveRecord::RecordNotUnique
    # The uniqueness validation isn't atomic with the insert, so a concurrent
    # request or double-submit can slip past it and hit the DB unique index on
    # (registrant_id, event_id). Treat it the same as a duplicate validation
    # failure instead of surfacing a 500.
    redirect_after_failed_create("This person is already registered for this event.")
  end

  def update
    authorize! @event_registration
    warn_if_locked_fields_submitted
    linked_organization_ids = @event_registration.organization_ids
    @event_registration.assign_attributes(event_registration_update_params)

    if @event_registration.save
      link_notices = link_connected_organizations(@event_registration.organization_ids - linked_organization_ids)
      # Marking transferred out — from the edit-form save OR the inline roster/
      # onboarding status chip (Turbo) — with no destination yet sends the admin
      # to the transfer screen to create/link the incoming registration. Handled
      # before respond_to so both the HTML and Turbo paths redirect (issue #1944).
      if @event_registration.saved_change_to_status? &&
         @event_registration.transfer_destination_pending? &&
         allowed_to?(:transfer?, @event_registration)
        return redirect_to transfer_event_registration_path(@event_registration, return_to: params[:return_to]), status: :see_other
      end

      notice = [ "Registration was successfully updated.", *link_notices ].join(" ")
      respond_to do |format|
        format.turbo_stream
        format.html {
          case params[:return_to]
          when "registrants" then redirect_to helpers.registrants_event_row_path(@event_registration.event, @event_registration.id), notice: notice, status: :see_other
          when "index" then redirect_to event_registrations_path, notice: notice, status: :see_other
          when "ticket" then redirect_to registration_ticket_path(@event_registration.slug), notice: notice, status: :see_other
          when "preview_reminder" then redirect_to preview_reminder_event_path(@event_registration.event), notice: notice, status: :see_other
          when "onboarding" then redirect_to helpers.onboarding_event_row_path(@event_registration.event, @event_registration.id), notice: notice, status: :see_other
          when "attendees" then redirect_to attendees_events_path, notice: notice, status: :see_other
          when "roster" then redirect_to roster_event_path(@event_registration.event), notice: notice, status: :see_other
          # Two ways back to the recipients page: the shout-outs section (the
          # feature-a-shout-out flow) or the recipient's own card (their name).
          when "recipients" then redirect_to recipients_event_path(@event_registration.event, anchor: "shout-outs"), notice: notice, status: :see_other
          when "recipient_card" then redirect_to helpers.recipients_event_card_path(@event_registration.event, @event_registration.slug), notice: notice, status: :see_other
          when "attendance" then redirect_to attendance_event_path(@event_registration.event), notice: notice, status: :see_other
          when "bulk_payments" then redirect_to helpers.bulk_payments_return_path(@event_registration.event), notice: notice, status: :see_other
          else
            # No explicit origin: keep admins in the management context (the
            # registrants list) rather than dropping them on the public
            # registration show.
            if allowed_to?(:manage?, with: EventRegistrationPolicy)
              redirect_to helpers.registrants_event_row_path(@event_registration.event, @event_registration.id), notice: notice, status: :see_other
            else
              redirect_to registration_ticket_path(@event_registration.slug), notice: notice, status: :see_other
            end
          end
        }
      end
    else
      respond_to do |format|
        format.turbo_stream { head :unprocessable_content }
        format.html do
          set_form_variables
          set_registration_form_submissions
          render :edit, status: :unprocessable_content
        end
      end
    end
  end

  # Inline toggle/edit of a single onboarding column from the event's Onboarding
  # matrix. `field` is one of EventRegistration::CHECKLIST_STEPS (audited row),
  # EventRegistration::DAY_FIELDS (plain boolean), or "fee_note" (free text).
  def update_onboarding
    authorize! @event_registration, to: :update_onboarding?
    @field = params[:field].to_s
    @day_count = @event_registration.event.day_count
    completed = ActiveModel::Type::Boolean.new.cast(params[:value])

    if @field == "fee_note"
      @event_registration.update(fee_note: params[:value])
    elsif EventRegistration::DAY_FIELDS.include?(@field)
      @event_registration.update(@field => completed)
      # Toggling a day rolls the attendance status forward/back (registered →
      # incomplete_attendance → attended). Flag it so the badge re-renders too.
      @status_synced = @event_registration.sync_attendance_status_to_days!
    elsif EventRegistration::CHECKLIST_STEPS.key?(@field)
      toggle_checklist_step(@field, completed)
      @event_registration.checklist_completions.reload
    else
      return head :unprocessable_content
    end

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to helpers.onboarding_event_row_path(@event_registration.event, @event_registration.id) }
    end
  end

  # Inline toggles of the event and CE "certificate issued" flags from the registrants
  # roster. Each replaces just its cell so the whole roster doesn't re-render.
  def toggle_certificate_issued
    authorize! @event_registration
    @event_registration.mark_certificate_issued!(ActiveModel::Type::Boolean.new.cast(params[:value]))
    respond_to_certificate_toggle
  end

  def toggle_ce_certificate_issued
    authorize! @event_registration, to: :toggle_certificate_issued?
    @event_registration.mark_ce_certificate_issued!(ActiveModel::Type::Boolean.new.cast(params[:value]))
    respond_to_certificate_toggle
  end

  # Inline correction of one registrant's sign-in/out times for one training day, from
  # the event's attendance report. Rows carry clock times only — the day comes from the
  # report section the editor was opened in — plus a blank row to add a session and a
  # Remove box to drop one. Registrants edit their own times from the CE callout; this
  # is the same editor for staff, without leaving the report.
  def update_attendance
    authorize! @event_registration, to: :update_attendance?
    date = AttendanceDayRows.date_from(params[:date])
    return head :unprocessable_content unless date

    rows = AttendanceDayRows.new(params, date)
    EventAttendanceEntriesUpdate.new(@event_registration, rows.entry_attributes, editor: current_user).save!
    redirect_to attendance_report_path(date), notice: "Attendance times updated.", status: :see_other
  rescue ActiveRecord::RecordInvalid => e
    flash[:alert] = error_sentence(e.record)
    # Hand the submitted times back so a rejected save doesn't cost the admin what
    # they typed; the editor reopens on this cell prefilled with them.
    flash[:attendance_rows] = rows.submitted
    redirect_to attendance_report_path(date, reopen: true), status: :see_other
  end

  # Follow-up screen shown after a registration is marked "transferred out":
  # pick the destination event so the incoming registration is created/linked
  # and the transfer trail is preserved (issue #1944).
  def transfer
    authorize! @event_registration, to: :transfer?
    @return_to = params[:return_to]
    @events = transfer_destination_events
    @preselected_event_id = @event_registration.transferred_to_registration&.event_id || params[:destination_event_id].presence&.to_i
    return if @preselected_event_id.nil? || @event_registration.transferred_to_registration

    @existing_destination = EventRegistration.includes(:event)
      .find_by(registrant_id: @event_registration.registrant_id, event_id: @preselected_event_id)
  end

  def process_transfer
    authorize! @event_registration, to: :transfer?
    destination_event = Event.find(params[:destination_event_id])

    # Enforce the same-format rule server-side, not just in the picker: an event
    # only transfers to another of its own format (on-demand ↔ on-demand). (#1944)
    unless transfer_destination_events.exists?(destination_event.id)
      return redirect_to_transfer(alert: "You can only transfer to another #{@event_registration.event.on_demand? ? "on-demand" : "scheduled"} event.")
    end

    # The registrant may already be registered for the destination event, which
    # would collide with the (registrant, event) uniqueness rule — link that
    # record as the transfer target instead of creating a duplicate.
    destination = EventRegistration.find_or_initialize_by(
      registrant_id: @event_registration.registrant_id,
      event_id: destination_event.id
    )
    previous_stop = @event_registration.transferred_from_registration
    if (alert = transfer_block_reason(destination, previous_stop))
      return redirect_to_transfer(alert: alert)
    end
    return send_back_to_previous_stop(previous_stop) if destination == previous_stop

    # Every stop stays on record: the new reg links to this one, which keeps its own money and history.
    destination.transferred_from_registration = @event_registration
    if destination.sent_back?
      # Transferring to the event they were sent back from picks that registration up again.
      destination.assign_attributes(returned_to_registration: nil, status: destination.status_before_transfer.presence || "registered",
        status_before_transfer: nil)
    end
    destination.intends_to_pay ||= @event_registration.intends_to_pay?
    destination.scholarship_requested ||= @event_registration.scholarship_requested?
    # Copy the registrant's progress/profile state forward so the new reg reflects
    # where they left off (money & CE resolve separately). Days attended, expected
    # payment method, buddy-pay, and the recipients-page feature/shout-out flag. (#1944)
    # Days attended carry per-day, compressing when the source had more days than
    # the destination so no completion is lost off the end.
    # An existing destination keeps the days it already has.
    carried_days = @event_registration.day_completion_carried_to(destination_event.day_count)
      .to_h { |field, completed| [ field, completed || destination[field] ] }
    destination.assign_attributes(
      carried_days.merge(
        expected_payment_method: @event_registration.expected_payment_method,
        someone_else_will_pay: @event_registration.someone_else_will_pay,
        shoutout: @event_registration.shoutout
      )
    )

    saved = ActiveRecord::Base.transaction do
      # Re-pointing a completed transfer to a different event: unlink the previously
      # recorded destination (it becomes a standalone reg) and re-merge its CE back
      # to the source before re-splitting to the newly chosen event. (#1944)
      previous = @event_registration.transferred_to_registration
      if previous && previous.event_id != destination_event.id
        EventRegistrationServices::TransferContinuingEducation.new(
          transferred_out: @event_registration, destination: previous
        ).revert
        previous.detach_from_transfer!
      end
      next false unless destination.save
      @event_registration.update!(status: "transferred_out") unless @event_registration.transferred_out?
      # Carry the transferring reg's org links onto the destination so the new reg
      # shares the same linked organizations — copied, not moved, so the source
      # keeps its own. (#1944)
      # The pinned submission and the "filled from the form" note travel with the
      # link, so the linking page keeps pairing each org with the answers that named it.
      @event_registration.event_registration_organizations.each do |source_link|
        destination.event_registration_organizations.find_or_create_by!(organization_id: source_link.organization_id) do |link|
          link.form_submission_id = source_link.form_submission_id
          link.form_autofill_changes = source_link.read_attribute(:form_autofill_changes)
        end
      end
      # The facilitator affiliation the transferring reg created follows it (ADR-0003 D6d).
      # A re-pointed destination gives back only the row an earlier transfer moved onto it.
      AffiliationServices::FollowTransfer.call(
        to: destination, from: [ @event_registration ], moved_only_from: [ previous ]
      )
      EventRegistrationServices::TransferContinuingEducation.new(
        transferred_out: @event_registration, destination: destination
      ).call
      true
    end

    if saved
      redirect_to edit_event_registration_path(destination, return_to: params[:return_to].presence),
        notice: "Transfer recorded — #{@event_registration.registrant.full_name} is now registered for #{destination_event.title}.",
        status: :see_other
    else
      @return_to = params[:return_to]
      @events = transfer_destination_events
      @preselected_event_id = destination_event.id
      flash.now[:alert] = destination.errors.full_messages.to_sentence
      render :transfer, status: :unprocessable_content
    end
  rescue ActiveRecord::RecordNotFound
    redirect_to_transfer(alert: "Select a destination event to transfer to.")
  end

  # Undo a transfer-out: restore the reg to its pre-transfer status, and (when a
  # destination was already recorded) unlink that destination and re-merge its CE
  # back to the source. (#1944)
  def revert_transfer
    authorize! @event_registration, to: :transfer?
    return redirect_to_transfer(alert: sent_back_alert) if @event_registration.sent_back?
    if @event_registration.onward_transfer_recorded?
      return redirect_to_transfer(alert: "#{@event_registration.registrant.full_name} has transferred again since. Undo the later transfer first.")
    end

    unless EventRegistrationServices::RevertTransfer.call(registration: @event_registration)
      redirect_to edit_event_registration_path(@event_registration, return_to: params[:return_to].presence),
        alert: "This registration isn't transferred out.", status: :see_other
      return
    end

    redirect_to edit_event_registration_path(@event_registration, return_to: params[:return_to].presence),
      notice: "Transfer undone — #{@event_registration.registrant.full_name} is back to #{@event_registration.attendance_status_label.downcase} on #{@event_registration.event.title}.",
      status: :see_other
  end

  # Corrects the status held before a transfer out, leaving the transfer and its money alone.
  def update_status_before_transfer
    authorize! @event_registration, to: :transfer?
    return redirect_to_transfer(alert: "This registration isn't transferred out.") unless @event_registration.transferred_out?

    label = EventRegistration::STATUS_BEFORE_TRANSFER_LABELS[params[:status_before_transfer]]
    return redirect_to_transfer(alert: "Select a status.") unless label

    @event_registration.update!(status_before_transfer: params[:status_before_transfer])
    redirect_to transfer_event_registration_path(@event_registration, return_to: params[:return_to].presence),
      notice: "Status before transfer saved as #{label.downcase}.", status: :see_other
  end

  # Admin toggle for the post-event survey — independent of the certificate toggle; clears/sets only its own timestamp.
  def toggle_post_survey
    authorize! @event_registration, to: :update?
    if @event_registration.post_survey_completed?
      @event_registration.clear_post_survey_completed!
    else
      @event_registration.mark_post_survey_completed!
    end
    redirect_back fallback_location: edit_event_registration_path(@event_registration),
                  notice: "Post-event survey updated."
  end

  def confirm
    @event_registration = EventRegistration.includes(registrant: [ user: :roles ], event: :location).find(params[:id])
    authorize! @event_registration, to: :confirm?
    @person = @event_registration.registrant
    @user = @person.user
    @return_to = params[:return_to]
  end

  def process_confirm
    @event_registration = EventRegistration.includes(registrant: :user).find(params[:id])
    authorize! @event_registration, to: :process_confirm?

    result = EventRegistrationServices::FollowUpActions.call(
      event_registration: @event_registration,
      person: @event_registration.registrant,
      send_confirmation_email: params[:send_confirmation_email] == "1",
      send_admin_fyi: params[:send_admin_fyi] == "1"
    )

    case params[:return_to]
    when "registrants" then redirect_to registrants_event_path(@event_registration.event), notice: result.summary
    when "index" then redirect_to event_registrations_path, notice: result.summary
    else redirect_to registration_ticket_path(@event_registration.slug), notice: result.summary
    end
  end

  def link_organization
    @event_registration = EventRegistration.includes(:event, :organizations, registrant: :form_submissions).find(params[:id])
    authorize! @event_registration, to: :link_organization?
    @person = @event_registration.registrant
    @linked_organizations = @event_registration.organizations.order(:name)
    # The registrant's global affiliations, keyed by org, so the editor can show
    # whether each linked org is also an active/inactive affiliation (removing a
    # link here leaves the affiliation untouched).
    @affiliations_by_org = @person.affiliations.group_by(&:organization_id)
    # Every registration-form submission and the org/title the registrant entered
    # on each. Normally there's one, but a registrant can have more (legacy or
    # duplicate data), so we surface them all rather than silently picking one.
    @submitted_entries = registration_submission_entries(@event_registration)
    @form_submission = @submitted_entries.first&.fetch(:submission)
    # The "primary" submitted org/title — the first submission that named an org
    # (else the first submission) — drives the suggested-match and comparison logic.
    primary = @submitted_entries.find { |entry| entry[:org_name].present? } || @submitted_entries.first
    @submitted_org_name = primary && primary[:org_name]
    @submitted_position = primary && primary[:position]
    # Each distinct submitted org name that isn't already in the database gets its
    # own "Create and link" row, so every typed-but-missing org can be resolved.
    submitted_names = @submitted_entries.filter_map { |entry| entry[:org_name].presence&.strip }.uniq { |name| name.downcase }
    existing_names = submitted_names.any? ?
      Organization.where("LOWER(name) IN (?)", submitted_names.map(&:downcase)).pluck(Arel.sql("LOWER(name)")).map(&:to_s).to_set :
      Set.new
    @creatable_org_names = submitted_names.reject { |name| existing_names.include?(name.downcase) }
    @potential_matches = if @submitted_org_name.present?
      Organization.remote_search(@submitted_org_name).where.not(id: @linked_organizations.ids).limit(10)
    else
      Organization.none
    end
    # Per linked org, for the two persistent notes on each card: the submitted
    # answers that differ from what's saved (and so weren't applied), and what the
    # form did write onto an org that already existed. An org no submission
    # describes gets neither.
    linked_count = @linked_organizations.size
    @profile_conflicts_by_org = @linked_organizations.index_with do |org|
      profile_diff_for(org, linked_count: linked_count)
    end
    @autofill_by_org = @event_registration.event_registration_organizations
      .index_by(&:organization_id)
      .transform_values(&:form_autofill_changes)
  end

  def select_organization
    @event_registration = EventRegistration.find(params[:id])
    authorize! @event_registration, to: :select_organization?
    return deny_locked_org_edit if @event_registration.editing_locked?
    @person = @event_registration.registrant
    organization = Organization.find_by(id: params[:organization_id])
    if organization.nil?
      redirect_to link_organization_event_registration_path(@event_registration, return_to: params[:return_to].presence), alert: "Choose an organization to link."
      return
    end

    notice = link_and_report(organization, verb: "linked", record_fills: true)

    redirect_to link_organization_event_registration_path(@event_registration, return_to: params[:return_to].presence), notice: notice
  end

  def create_organization
    @event_registration = EventRegistration.find(params[:id])
    authorize! @event_registration, to: :create_organization?
    return deny_locked_org_edit if @event_registration.editing_locked?
    @person = @event_registration.registrant
    # Build the org from a name the registrant actually typed on the form, so the
    # button can't be used to create an arbitrary org — it only resolves a pending
    # submitted name. A specific name is passed when there are several submissions;
    # otherwise default to the first submitted name.
    submitted_names = submitted_organization_names(@event_registration)
    requested = params[:organization_name].presence
    name = requested ? submitted_names.find { |submitted| submitted.casecmp?(requested) } : submitted_names.first
    if name.blank?
      redirect_to link_organization_event_registration_path(@event_registration, return_to: params[:return_to].presence), alert: "No submitted organization name to create from."
      return
    end

    # Reuse an existing org with that name rather than creating a duplicate.
    existing = Organization.where("LOWER(name) = ?", name.strip.downcase).first
    organization = existing || Organization.create!(name: name.strip, organization_status: OrganizationStatus.find_by(name: "Active"))

    # Only an org that already existed gets the persistent "filled from the form"
    # note — on one we just created from the submission, everything came from the
    # form, so there's nothing to flag as changed.
    notice = link_and_report(organization, verb: existing ? "linked" : "created and linked", record_fills: existing.present?)

    redirect_to link_organization_event_registration_path(@event_registration, return_to: params[:return_to].presence), notice: notice
  end

  def unlink_organization
    @event_registration = EventRegistration.find(params[:id])
    authorize! @event_registration, to: :unlink_organization?
    return deny_locked_org_edit if @event_registration.editing_locked?
    organization = Organization.find(params[:organization_id])

    # Intentional UX choice: "Unlink" only removes the org from this registration and
    # deliberately leaves the person's global Affiliation intact. Affiliations are managed
    # on the Person record, not here — the Unlink button's confirm dialog warns about this.
    @event_registration.event_registration_organizations.where(organization_id: organization.id).destroy_all

    redirect_to link_organization_event_registration_path(@event_registration, return_to: params[:return_to].presence), notice: "#{organization.name} unlinked from this registration."
  end

  def destroy
    authorize! @event_registration
    event = @event_registration.event
    if !@event_registration.deletable?
      flash[:alert] = "This registration can't be deleted because it has financial records (payments, scholarships, or the like, including on its CE registration) or attendance on record."
    elsif @event_registration.destroy
      flash[:notice] = "Registration deleted."
    else
      flash[:alert] = @event_registration.errors.full_messages.to_sentence
    end

    case params[:return_to]
    when "registrants" then redirect_to registrants_event_path(event)
    when "onboarding" then redirect_to onboarding_event_path(event)
    when "attendees" then redirect_to attendees_events_path
    when "roster" then redirect_to roster_event_path(event)
    when "recipients", "recipient_card" then redirect_to recipients_event_path(event)
    else redirect_to event_registrations_path
    end
  end

  # Optional hooks for setting variables for forms or index
  def set_form_variables
    @events =
      Event.where(published: true)
           .or(Event.where(id: @event_registration.event_id))
           .distinct
           .order(start_date: :desc)

    if @event_registration.event_id.present?
      @exclude_registrant_ids = @event_registration.event.event_registrations.pluck(:registrant_id).join(",")
    end
  end

  private

  # Sorts on the text each index column shows: the registrant's "First Last",
  # the event's title, and the registration date.
  def apply_sort(scope, column, direction)
    dir = direction.to_sym
    case column
    when "registrant"
      people = Person.arel_table
      scope.joins(:registrant).reorder(people[:first_name].public_send(dir), people[:last_name].public_send(dir), id: dir)
    when "event"
      events = Event.arel_table
      scope.joins(:event).reorder(events[:title].public_send(dir), events[:start_date].public_send(dir), id: dir)
    when "created_at"
      scope.reorder(created_at: dir, id: dir)
    end
  end

  def respond_to_certificate_toggle
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to helpers.registrants_event_row_path(@event_registration.event, @event_registration.id) }
    end
  end

  def set_registration_form_submissions
    registration_form = @event_registration.event&.registration_form
    @form_submissions = registration_form ? @event_registration.registrant.form_submissions
      .where(form: registration_form, event: @event_registration.event)
      .order(:created_at) : FormSubmission.none
  end

  def dedupe_config
    # Opened from an event's registrants page (bulk actions) → scope the suggested
    # duplicates to that event and return the eyebrow there; opened from the global
    # registrations index → all registrations, default eyebrow.
    dedupe_event = Event.find_by(id: params[:event_id])
    finder_scope = dedupe_event ? EventRegistration.where(event: dedupe_event) : EventRegistration.all

    {
      model_class: EventRegistration,
      domain: :event_registrations,
      search_hint: "Search by name, email, event, FileMaker code, or portal ID",
      candidate_finder: -> { EventRegistrationServices::DuplicateFinder.new(finder_scope).groups },
      back_path: dedupe_event ? registrants_event_path(dedupe_event) : nil,
      back_label: dedupe_event ? "Registrants" : nil,
      subtitle: dedupe_event ? "Showing possible duplicate registrations for #{dedupe_event.title}." : nil,
      editable_columns: %w[
        status status_before_transfer expected_payment_method fee_note shoutout intends_to_pay
        someone_else_will_pay invoice_requested scholarship_requested w9_requested
        payment_unresolved completed_day_1 completed_day_2 completed_day_3 completed_day_4
        completed_day_5 certificate_sent_at post_survey_completed_at filemaker_code slug
      ],
      union_columns: %w[filemaker_code],
      column_labels: { "slug" => "Ticket link" },
      field_links: { "slug" => ->(registration) { registration_ticket_path(registration.slug) } },
      choice_options: ->(keep, delete) {
        links = [ keep, delete ].select { |registration| registration.slug.present? }
        { "slug" => links.map { |registration| [ "#{registration.slug} · #{registration.decorate.registrant_label}", registration.slug ] } }
      },
      merge_outcomes: ->(keep, delete) {
        fields = {}
        if delete.slug.present?
          fields["slug"] = { delete: { text: "stops working unless picked", loss: true }, keep: "the link not picked stops working" }
        end
        if (status = EventRegistrationServices::RegistrationMerge.new(keep, delete).status_after_merge)
          fields["status"] = { keep: "becomes #{EventRegistration::ATTENDANCE_STATUS_LABELS.fetch(status).downcase} from the days filled in" }
          fields["status"][:delete] = "kept: the days carry it" if status == delete.status
        end
        { fields: fields }
      },
      fill_blank_columns: EventRegistrationServices::RegistrationMerge::FILLED_COLUMNS,
      hidden_columns: ->(keep, delete) {
        EventRegistration::DAY_FIELDS.drop([ keep.event, delete.event ].compact.map(&:day_count).max || 1)
      },
      # The (registrant_id, event_id) index means two registrations only ever
      # collide when their registrants are different Person records. Merging keeps
      # them separate — say so, so the admin also merges the people if they match.
      merge_notes: ->(keep, delete) {
        registrant_note = if keep.registrant_id != delete.registrant_id
          "These registrations have different registrants (#{keep.decorate.registrant_label} vs #{delete.decorate.registrant_label}). Merging combines the registrations only — the two people stay separate. Merge them in the people deduper too if they're the same person."
        end
        [ registrant_note, *EventRegistrationServices::RegistrationMerge.new(keep, delete).notes(ticket_pickable: true) ].compact
      },
      merge_blocks: ->(keep, delete) { EventRegistrationServices::RegistrationMerge.new(keep, delete).blocks },
      merge_keeper: ->(keep, delete) {
        @registration_merge = EventRegistrationServices::RegistrationMerge.new(keep, delete).tap(&:prepare)
      },
      after_merge: ->(_keep) { @registration_merge.reconcile! },
      record_extras: ->(registration) {
        [ registration.registrant&.preferred_email.presence, registration.attendance_status_label ].compact.join(" · ").presence
      }
    }
  end

  def redirect_after_failed_create(alert)
    case params[:return_to]
    when "registrants" then redirect_to registrants_event_path(@event_registration.event), alert: alert
    else redirect_to event_registrations_path, alert: alert
    end
  end

  def set_event_registration
    @event_registration = EventRegistration.includes({ registrant: [ { user: :roles }, { affiliations: :organization } ] }, { event: [ :location, :event_forms ] }, :organizations, comments: [ :created_by, :updated_by ]).find(params[:id])
  end

  # Back to the report in read mode, scrolled to the day cell that was edited, keeping
  # whichever view the admin had open. `reopen:` puts that cell back into edit mode.
  def attendance_report_path(date, reopen: false)
    # `row` names the reported line the editor was opened on — a registrant reported
    # once per CE licence has one cell per licence, and only that one should reopen.
    cell = helpers.attendance_cell_id(params[:row].presence || @event_registration.id, date)
    attendance_event_path(@event_registration.event,
      ce: params[:ce].presence, ce_payment: params[:ce_payment].presence, group: params[:group].presence, return_to: params[:return_to].presence,
      edit: (cell if reopen), anchor: cell)
  end

  # Events a registrant can be transferred into: events of the same format as
  # the one they're leaving — an on-demand event only transfers to another
  # on-demand event, and a scheduled (non-on-demand) event only to another
  # scheduled event — whether or not they're published, excluding the source
  # event, most recent first.
  def redirect_to_transfer(alert:)
    redirect_to transfer_event_registration_path(@event_registration, return_to: params[:return_to].presence),
      alert: alert, status: :see_other
  end

  # Why this transfer can't be recorded as asked, or nil when it can.
  def transfer_block_reason(destination, previous_stop)
    name = @event_registration.registrant.full_name
    if @event_registration.sent_back?
      sent_back_alert
    elsif @event_registration.onward_transfer_recorded?
      "#{name} has transferred again since. Undo the later transfer first."
    elsif destination == previous_stop && (later = @event_registration.transferred_to_registration)
      "Undo the transfer to #{later.event.title} first, then send #{name} back to #{previous_stop.event.title}."
    elsif destination != previous_stop && @event_registration.earlier_stops.include?(destination)
      "#{name} came here through #{previous_stop.event.title}. Send them back one stop at a time."
    elsif destination != previous_stop && destination.stands_apart_from_transfer?(@event_registration)
      "#{name} already has a registration for #{destination.event.title} with its own " \
        "payments or transfer. Sort that registration out first, then transfer."
    end
  end

  def sent_back_alert
    "#{@event_registration.registrant.full_name} was sent back to #{@event_registration.returned_to_registration.event.title}. " \
      "Manage their transfer from that registration."
  end

  # Sending someone back to the stop they came from undoes that transfer. This registration
  # stays on record as transferred out, notes where they went, and its money goes back with them.
  def send_back_to_previous_stop(previous_stop)
    ActiveRecord::Base.transaction do
      EventRegistrationServices::RevertTransfer.call(registration: previous_stop)
      @event_registration.update!(returned_to_registration: previous_stop)
    end
    redirect_to edit_event_registration_path(previous_stop, return_to: params[:return_to].presence),
      notice: "Transfer undone — #{previous_stop.registrant.full_name} is back to #{previous_stop.attendance_status_label.downcase} on #{previous_stop.event.title}.",
      status: :see_other
  end

  def transfer_destination_events
    Event.where(on_demand: @event_registration.event.on_demand)
         .where.not(id: @event_registration.event_id)
         .order(start_date: :desc)
  end

  # Creates the audited completion row for a checklist step (recording who/when),
  # or removes it — so an unchecked step leaves no trace.
  def toggle_checklist_step(step, completed)
    completion = @event_registration.checklist_completions.find_by(step: step)
    if completed && completion.nil?
      @event_registration.checklist_completions.create(step: step, completed_by: current_user, completed_at: Time.current)
    elsif !completed && completion
      completion.destroy
    end
  end

  # Strong parameters
  def event_registration_params
    params.require(:event_registration).permit(
      :event_id, :registrant_id, :status,
      :scholarship_requested,
      :shoutout,
      :intends_to_pay,
      :someone_else_will_pay,
      :expected_payment_method,
      :fee_note,
      *EventRegistration::DAY_FIELDS,
      organization_ids: [],
      registrant_attributes: [ :id, :shoutout_text ],
      comments_attributes: [ :id, :topic, :body, :flagged, :_destroy ],
      notifications_attributes: Notification::PERMITTED_LOG_ATTRIBUTES
    )
  end

  def event_registration_update_params
    return locked_editable_params if @event_registration.editing_locked?
    if allowed_to?(:manage?, with: EventRegistrationPolicy)
      event_registration_params.merge(completed_on_params)
    else
      params.require(:event_registration).permit(:status)
    end
  end

  def completed_on_params
    return {} unless allowed_to?(:edit_completed_on?, @event_registration)

    params.require(:event_registration).permit(:marked_attended_on)
  end

  # A transferred-out reg keeps only comments and communications editable (#1944).
  LOCKED_EDITABLE_KEYS = %w[ comments_attributes notifications_attributes ].freeze

  def locked_editable_params
    params.fetch(:event_registration, {}).permit(
      comments_attributes: [ :id, :topic, :body, :flagged, :_destroy ],
      notifications_attributes: Notification::PERMITTED_LOG_ATTRIBUTES
    )
  end

  # Warn rather than silently swallow: if a locked reg's form somehow submits fields
  # beyond comments/communications, tell the admin they were ignored.
  def warn_if_locked_fields_submitted
    return unless @event_registration.editing_locked?
    ignored = params.fetch(:event_registration, {}).keys.map(&:to_s) - LOCKED_EDITABLE_KEYS
    return if ignored.empty?
    flash[:alert] = "This registration was transferred out and is locked — only comments and communications were saved. Undo the transfer to edit anything else."
  end

  def block_locked_registration
    return unless @event_registration.editing_locked?
    redirect_to(request.referer.presence || edit_event_registration_path(@event_registration),
      alert: "#{@event_registration.registrant&.full_name} was transferred out — this registration is locked. Undo the transfer to make changes.",
      status: :see_other)
  end

  def deny_locked_org_edit
    redirect_to link_organization_event_registration_path(@event_registration, return_to: params[:return_to].presence),
      alert: "This registration was transferred out and is locked. Undo the transfer to change linked organizations."
  end

  def csv_export(registrations)
    CSV.generate(headers: true) do |csv|
      csv << [ "First name", "Last name", "Email", "Phone", "Event", "Status", "Scholarship", "Scholarship completed", "Payment status", "Intends to pay", "Payment total", "Paid amount", "Scholarship amount", "Discounted amount", "Other transfer registration total", "Other transfer registration paid", "Other transfer registration scholarship", "Other transfer registration discounted", "CE status", "CE paid", "Other transfer registration CE paid", "CE due" ]
      registrations.each do |er|
        r = er.registrant
        e = er.event
        scholarships = er.effective_scholarships
        cost_required = e&.cost_cents.to_i > 0
        csv << [
          r&.first_name.to_s,
          r&.last_name.to_s,
          r&.preferred_email.to_s,
          r&.phone_number.to_s,
          e&.title.to_s,
          er.attendance_status_report_label,
          scholarships.any? ? "Yes" : "No",
          scholarships.any?(&:tasks_completed?) ? "Yes" : "No",
          cost_required ? er.payment_status_label : "",
          er.intends_to_pay? ? "Yes" : "No",
          *er.decorate.own_money_csv_cells,
          *er.decorate.other_transfer_money_csv_cells,
          er.ce_registered? ? er.ce_status_label.to_s : "",
          csv_dollars(er.ce_amount_paid_cents),
          er.decorate.other_transfer_ce_paid_csv_cell,
          csv_dollars(er.ce_amount_due_cents)
        ]
      end
    end
  end

  # Each of this event's registration-form submissions' FormSubmission#org_entry, oldest
  # first — events can share a form, so another event's submissions are left out. Memoized:
  # the linking actions ask for these entries half a dozen times per request
  # (profile, address, position, then again to build the notice).
  def registration_submission_entries(registration)
    @registration_submission_entries ||= {}
    @registration_submission_entries[registration.id] ||= build_registration_submission_entries(registration)
  end

  # A transferred-in registrant who didn't also register at the new event
  # answered on the original, so read the answers from wherever they live. (#1944)
  def build_registration_submission_entries(registration)
    answers_registration = registration.form_answers_registration
    form = answers_registration.event.registration_form
    return [] unless form

    entries = registration.registrant.form_submissions
      .where(form: form, event: answers_registration.event)
      .order(:created_at)
      .includes(:event, form_answers: :form_field)
      .map(&:org_entry)

    # Attach the matching DB org (if any) for each submitted name, so the view can
    # show its city/state next to the answer. Batched to avoid a query per entry.
    names = entries.filter_map { |entry| entry[:org_name].presence&.strip&.downcase }.uniq
    orgs_by_name = names.any? ?
      Organization.where("LOWER(name) IN (?)", names).index_by { |org| org.name.to_s.downcase } :
      {}
    entries.each { |entry| entry[:organization] = entry[:org_name].present? ? orgs_by_name[entry[:org_name].strip.downcase] : nil }
    entries
  end

  # Distinct, non-blank org names the registrant typed across their registration-form
  # submissions (case-insensitive dedupe, first spelling wins).
  def submitted_organization_names(registration)
    registration_submission_entries(registration)
      .filter_map { |entry| entry[:org_name].presence&.strip }
      .uniq { |name| name.downcase }
  end

  # The submission entry whose answers describe `organization`: the one pinned on
  # the link when it was made, else the one whose typed org name matches, else —
  # only when the pairing is unambiguous, i.e. a single submission and a single
  # linked org — that sole entry, which covers a registrant who named no org and an
  # admin resolving a typo'd "Acme Inc" to the saved "Acme Corporation". Nil
  # otherwise: an extra org an admin linked by hand isn't the one the registrant
  # wrote about, so none of the submitted answers apply to it.
  # Memoized per org: a linking action asks for the entry and then again for the
  # conflict note, and the fallback counts the registration's linked orgs.
  def submission_entry_for(registration, organization, linked_count: nil)
    @submission_entries_by_org ||= {}
    return @submission_entries_by_org[organization.id] if @submission_entries_by_org.key?(organization.id)

    @submission_entries_by_org[organization.id] = find_submission_entry(registration, organization, linked_count)
  end

  # Every submission entry whose answers describe `organization` (not just the
  # first): the pinned one, plus every one whose typed org name matches. Falls
  # back to the sole entry only when the pairing is unambiguous (one submission,
  # one linked org) — the same rule as find_submission_entry. Used to back-apply
  # the metadata link to all of a registrant's submissions that named this org.
  def submission_entries_for(registration, organization)
    entries = registration_submission_entries(registration)
    pinned = pinned_submission_ids(registration)[organization.id]
    matches = entries.select do |entry|
      entry[:submission].id == pinned ||
        (entry[:org_name].present? && entry[:org_name].strip.casecmp?(organization.name.to_s.strip))
    end
    return matches if matches.any?
    return [] unless entries.one?

    registration.organizations.count == 1 ? entries : []
  end

  def find_submission_entry(registration, organization, linked_count)
    entries = registration_submission_entries(registration)
    # The pinned submission wins: the name and sole-org rules below are re-derived
    # on every request, so an org linked under a name the registrant didn't type
    # would otherwise lose its answers (and its discrepancy note) the moment a
    # second org is linked.
    pinned = pinned_submission_ids(registration)[organization.id]
    match = pinned && entries.find { |entry| entry[:submission].id == pinned }
    match ||= entries.find { |entry| entry[:org_name].present? && entry[:org_name].strip.casecmp?(organization.name.to_s.strip) }
    return match if match
    return unless entries.one?

    entries.first if (linked_count || registration.organizations.count) == 1
  end

  # The submission pinned on each of this registration's org links, by org id.
  # Loaded once: the linking page asks for every linked org.
  def pinned_submission_ids(registration)
    @pinned_submission_ids ||= registration.event_registration_organizations
      .pluck(:organization_id, :form_submission_id).to_h
  end

  # The submitted answers for this org that differ from a value already on it, for
  # the linking flash and the per-card note. Empty when no submission describes it,
  # so one org's answers are never reported against another.
  def profile_diff_for(organization, linked_count: nil)
    entry = submission_entry_for(@event_registration, organization, linked_count: linked_count)
    return [] unless entry

    OrganizationServices::ProfileDiff.for_entry(organization: organization, entry: entry)
  end

  # Orgs connected from the edit form get the same linking core as the linking editor.
  def link_connected_organizations(organization_ids)
    Organization.where(id: organization_ids).map do |organization|
      link_and_report(organization, verb: "linked", record_fills: true)
    end
  end

  # Link the org to the registration, write the answers of the submission that
  # names it onto the org (a valid answer replaces what's saved; the flash names
  # what it replaced so newer edits can be reapplied), and build the flash notice — via the linking core
  # shared with the form submission editor. The link row is created first so
  # submission_entry_for counts it when deciding whether the pairing is
  # unambiguous. `record_fills` keeps a persistent note of what the form changed.
  def link_and_report(organization, verb:, record_fills:)
    link = @event_registration.event_registration_organizations.find_or_create_by!(organization: organization)
    entry = submission_entry_for(@event_registration, organization)
    # Attribute the org writes below to the submission that named it, so linking an
    # org that wasn't a clean match shows up in that submission's changes audit.
    Current.form_submission_id = entry[:submission].id if entry

    result = OrganizationServices::LinkSubmittedOrganization.call(
      person: @event_registration.registrant,
      organization: organization,
      entry: entry,
      scenario: @event_registration.event.linking_scenario,
      training_date: @event_registration.event.starts_on,
      event_registration: @event_registration
    )

    # Pin the pairing even when nothing was saved, so the per-card notes survive.
    link.record_form_submission(entry[:submission]) if entry
    # Back-apply the resolution onto every submission this org describes, so each
    # reads as linked in its own editor too (even under a name mismatch). A
    # registrant can have several submissions naming the same org; the pin and
    # profile note above stay on the single primary entry, but the metadata link
    # fans out to all of them.
    submission_entries_for(@event_registration, organization).each do |describing|
      describing[:submission].link_organization!(organization.id)
    end
    link.record_autofill(result.saved) if record_fills

    warning = result.warning(organization: organization)
    flash[:warning] = warning if warning
    result.notice(organization: organization, verb: verb)
  end
end
