class EventPolicy < ApplicationPolicy
  # See https://actionpolicy.evilmartians.io/#/writing_policies
  #
  # override or add new rules here that are not defined in ApplicationPolicy
  authorize :person, optional: true, allow_nil: true
  authorize :event_invites, optional: true, allow_nil: true

  def index?
    true
  end

  # Powers the admin "favorite event" autocomplete on user accounts. Admin-only
  # so the endpoint never exposes unpublished/private events to other users.
  def search?
    admin?
  end

  # The cross-event report suite (revenue, participation, scholarships, the
  # reports hub, and the attendees index). Admins see the whole org; an event
  # owner sees the same pages narrowed to their own events by the :reportable
  # relation scope, so the unfiltered view needs no gate beyond "has events to
  # report on" — the rows, not the page, carry the authorization.
  def cross_event_reports?
    admin? || owns_events?
  end

  # The display-template gallery, reached from the event form's layout picker.
  # Its own rule rather than an alias of new?: the controller authorizes without a
  # record, so owner? has no Event to check and any manage?-derived rule would
  # collapse to admin-only — locking out the event owners who reach it from the
  # form. Gated on "has events to preview", with the :reportable scope narrowing
  # the sample event to their own.
  def templates_gallery?
    admin? || owns_events?
  end

  # A single-event slice of those reports — reached from the per-event Reports and
  # Roster tabs, which pass event_id — is visible to that event's owner too. The
  # controller resolves event_id to the Event and authorizes against it here, so
  # owner? has a real record to check.
  def event_reports?
    admin? || owner?
  end

  # Rows the report suite may show: every event for an admin, only their own for
  # anyone else. Applied as a scope rather than trusting the event_id filter, so
  # no combination of filter params (including an `event_id[]` array, which
  # `find_by` collapses to one record while a raw `where` would not) can widen a
  # report past what the viewer is allowed to see.
  relation_scope(:reportable) do |relation|
    next relation if admin?
    next relation.none unless authenticated?
    relation.where(created_by_id: user.id)
  end

  # Owners see their own event's page unconditionally — same as an admin — so they
  # can preview a draft (unpublished, not yet publicly visible) before anyone else
  # can, which is what the layout-template previews rely on.
  def show?
    return true if admin? || owner?

    access? && visible_to_viewer?
  end

  # The invite gate: an invite-only event opens only to holders of its invite link,
  # its active registrants, its owner, and admins. Every other event passes.
  def access?
    return true unless record.invite_only?

    admin? || owner? || invited?
  end

  # Who can see the public "Your event team" roster. Mirrors event visibility for
  # now, but kept as its own rule (rather than delegating to show?) so we can
  # tighten it later — e.g. registrants only — without affecting event show access.
  def staff?
    return true if admin?

    access? && visible_to_viewer?
  end

  def register?
    authenticated? && record.published? && access?
  end

  def edit?
    admin? || owner?
  end

  def update?
    admin? || owner?
  end

  def manage?
    admin? || owner?
  end

  # Copying makes a brand-new event, and creating events is admin-only.
  def copy?
    admin?
  end

  # Who can view/manage an event's registrants. Mirrors manage? for now, but kept
  # as its own rule so registrant access can be tightened later without affecting
  # other manage? actions.
  def registrants?
    manage?
  end

  # The per-event roster (active registrants + demographics) is owner-visible like
  # the rest of the event's management pages.
  def roster?
    manage?
  end

  # The per-event attendance (CE sign-in) report shows registrant PII, so it's
  # gated like the dashboard — admins and the event's owner.
  def attendance?
    admin? || owner?
  end

  def dashboard?
    admin? || owner?
  end

  def reset_invite_link?
    manage?
  end

  def edit_staff?
    manage?
  end

  def update_staff?
    manage?
  end

  def recipients?
    manage?
  end

  def bulk_payments?
    manage?
  end

  def invoice?
    manage?
  end

  # Who can view a person's form submissions for this event
  def form_submissions?
    manage?
  end

  # Who can view one specific person's registration submission for this event:
  # the event's submission managers, or that person viewing their own. The person
  # is passed as context because the admin-side person_id fallback authorizes
  # against the event while still allowing the registrant themselves through.
  def person_form_submission?
    form_submissions? || (person.present? && user&.person_id == person.id)
  end

  def preview_reminder?
    manage?
  end

  def send_reminder?
    manage?
  end

  # Use caution - This allows pasting scripts
  def google_analytics?
    admin?
  end

  params_filter do |params|
    permitted = [ :cost,
                  :discount_code,
                  :discount_amount,
                  :created_by_id,
                  :location_id,
                  :title,
                  :abbreviation,
                  :pre_title,
                  :videoconference_url,
                  :videoconference_label,
                  :videoconference_passcode,
                  :short_description,
                  :rhino_header,
                  :rhino_description,
                  :ce_hours_offered,
                  :ce_hours_cost,
                  :ce_hours_request_deadline,
                  :ce_payment_due_deadline_date,
                  :ce_payment_due_deadline_time,
                  :ce_timesheets_enabled,
                  :ce_timesheet_opens_offset_minutes,
                  :ce_timesheet_closes_at_date,
                  :ce_timesheet_closes_at_time,
                  :payment_due_deadline_date,
                  :payment_due_deadline_time,
                  :completion_deadline,
                  :autoshow_cost,
                  :autoshow_date,
                  :autoshow_location,
                  :autoshow_registration,
                  :autoshow_time,
                  :autoshow_title,
                  :autoshow_videoconference_link,
                  :autoshow_videoconference_label,
                  :autoshow_pre_date_text,
                  :autoshow_registration_close,
                  :public_registration_enabled,
                  :signed_in_one_click_enabled,
                  :autoshow_registration_details,
                  :template,
                  :hint_dates,
                  :hint_times,
                  :hint_registration_cost,
                  :pre_title,
                  :pre_date_text,
                  :facilitator_training,
                  :on_demand,
                  :featured,
                  :start_date, :start_date_date, :start_date_time,
                  :end_date, :end_date_date, :end_date_time,
                  :custom_daily_times,
                  :registration_close_date, :registration_close_date_date, :registration_close_date_time,
                  :published,
                  :publicly_visible,
                  :publicly_featured,
                  :invite_only,
                  category_ids: [],
                  sector_ids: [],
                  primary_asset_attributes: [ :id, :file, :_destroy ],
                  gallery_assets_attributes: [ :id, :file, :_destroy ],
                  registration_ticket_callouts_attributes: [ :id, :builtin_key, :title, :subtitle, :description, :callout_type, :icon_class, :color_class, :display_from, :payment_access_gated, :ce_payment_access_gated, :attended_gated, :published, :reset_to_default, :_destroy,
                    { registration_ticket_callout_forms_attributes: [ :id, :form_id, :display_from, :_destroy ] },
                    { registration_ticket_callout_resources_attributes: [ :id, :resource_id, :subtitle, :page_content, :_destroy ] } ],
                  event_staffs_attributes: [ :id, :person_id, :title, :expected_to_attend, :bio, :_destroy ],
                  event_days_attributes: [ :id, :day_number, :start_time, :end_time ]
        ]

    permitted.prepend(:ga4_snippet, :gtm_head_snippet, :gtm_body_snippet) if admin?

    params.permit(*permitted)
  end

  alias_rule :preview?, to: :edit?

  private

  def visible_to_viewer?
    return false if record.ended? && !record.published?

    record.publicly_visible? || (authenticated? && record.published?)
  end

  def invited?
    record.invite_token_matches?(event_invites&.dig(record.id.to_s)) || registered?
  end

  def registered?
    authenticated? && user.person_id.present? &&
      record.event_registrations.active.exists?(registrant_id: user.person_id)
  end

  def owner?
    return false unless authenticated?
    return false unless record.is_a?(Event)
    record.created_by == user
  end

  # Whether there is anything for this user to report on at all — the gate on the
  # unfiltered report pages, so a user who owns no events doesn't land on a suite
  # of empty reports.
  def owns_events?
    authenticated? && Event.exists?(created_by_id: user.id)
  end

  relation_scope do |relation|
    next relation if admin?

    ended_cutoff = Event::CARD_ARCHIVE_AGE.ago

    if authenticated?
      relation
        .joins(
          ActiveRecord::Base.sanitize_sql_array([
            "LEFT OUTER JOIN event_registrations
               ON event_registrations.event_id = events.id
               AND event_registrations.status IN (?)
             LEFT OUTER JOIN people
               ON people.id = event_registrations.registrant_id",
            EventRegistration::ACTIVE_STATUSES
          ])
        )
        .published
        .where("(events.end_date >= :ended_cutoff AND (events.invite_only = FALSE OR events.created_by_id = :user_id)) OR people.id = :person_id",
               ended_cutoff:, user_id: user.id, person_id: user.person_id)
        .distinct
    else
      relation.publicly_visible.published.listed.where(end_date: ended_cutoff..)
    end
  end
end
