class Event < ApplicationRecord
  include Featureable, Publishable, TagFilterable, Trendable, WindowsTypeFilterable
  include ActionText::Attachable
  include RemoteSearchable

  # Grace window on either side of the event during which the videoconference
  # link is available to paid registrants.
  VIDEOCONFERENCE_JOIN_BUFFER = 30.minutes

  # How long a finished event stays on the events index as a card; admins then see it in the archive list.
  CARD_ARCHIVE_AGE = 12.months

  # Display templates for the public show page. "none" is the plain current
  # layout (white page, content as-authored); the rest wrap the same
  # admin-curated content (header image, details, description) — respecting every
  # autoshow_* toggle — in a branded frame. Keyed hash carries the picker label
  # and blurb; render each via app/views/events/templates/_<key>.html.erb.
  TEMPLATE_NONE = "none".freeze
  TEMPLATES = {
    TEMPLATE_NONE => { label: "None (current)", blurb: "Plain white page — your content exactly as authored." },
    "centered" => { label: "Centered", blurb: "Brand-polished centered layout with a rainbow accent and gold button." },
    "editorial" => { label: "Editorial", blurb: "Warm cream page with the description on a white paper card. Best for text-heavy events." },
    "sidebar" => { label: "Details sidebar", blurb: "Two columns: description on the left, a sticky details and register card on the right." },
    "hero" => { label: "Navy hero", blurb: "Bold navy hero with the title and details beside your header image." }
  }.freeze
  TEMPLATE_KEYS = TEMPLATES.keys.freeze

  # When registrants can start editing their CE timesheet, in minutes from the
  # event's start (negative = before); each training day's sign-in opens the same
  # amount from that day's start. Defaults to 30 minutes before, since early
  # arrivals sign in ~10 min early.
  CE_TIMESHEET_OPENS_OFFSETS = {
    -10_080 => "1 week before the start",
    -4_320 => "3 days before the start",
    -1_440 => "1 day before the start",
    -120 => "2 hours before the start",
    -60 => "1 hour before the start",
    -30 => "30 minutes before the start",
    0 => "At the start",
    30 => "30 minutes after the start",
    60 => "1 hour after the start",
    1_440 => "1 day after the start"
  }.freeze

  has_rich_text :rhino_header
  has_rich_text :rhino_description

  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true
  belongs_to :location, optional: true
  has_many :bookmarks, as: :bookmarkable, dependent: :destroy
  has_many :event_registrations, dependent: :destroy
  has_many :topic_subscriptions, foreign_key: :interested_event_id, inverse_of: :interested_event, dependent: :nullify
  has_many :event_staffs, dependent: :destroy
  has_many :event_forms, dependent: :destroy
  has_many :event_days, -> { order(:day_number) }, dependent: :destroy, inverse_of: :event
  has_many :discounts, dependent: :nullify
  has_many :registration_ticket_callouts, -> { ordered }, dependent: :destroy, inverse_of: :event
  # Block destroying an event that has submissions (registrations, scholarship
  # applications, payments). Submissions that were never tied to an event are
  # unaffected. Destroying instead would orphan the payments that hang off a
  # submission (payments have an FK to form_submissions and no dependent rule).
  has_many :form_submissions, dependent: :restrict_with_error
  has_many :form_completions, dependent: :destroy

  has_many :categorizable_items, dependent: :destroy, inverse_of: :categorizable, as: :categorizable
  has_many :sectorable_items, as: :sectorable, dependent: :destroy
  # Asset associations
  has_one :primary_asset, -> { where(type: "PrimaryAsset") },
          as: :owner, class_name: "PrimaryAsset", dependent: :destroy
  has_many :gallery_assets, -> { where(type: "GalleryAsset") },
           as: :owner, class_name: "GalleryAsset", dependent: :destroy
  has_many :assets, as: :owner, dependent: :destroy
  # has_many through
  has_many :forms, through: :event_forms
  has_many :registrants, through: :event_registrations, class_name: "Person"
  has_many :staff_members, through: :event_staffs, source: :person
  has_many :categories, through: :categorizable_items
  has_many :sectors, through: :sectorable_items

  accepts_nested_attributes_for :event_staffs, allow_destroy: true,
    reject_if: proc { |attrs| attrs["person_id"].blank? }
  accepts_nested_attributes_for :event_days
  accepts_nested_attributes_for :registration_ticket_callouts, allow_destroy: true,
    # Reject only blank *new* callouts; existing rows (with an id) must always
    # process so a control-only built-in row's hidden/position toggle persists even
    # though it submits no title.
    reject_if: proc { |attrs| attrs["id"].blank? && attrs["title"].blank? }

  # Callbacks
  # prepend so this runs before dependent: :destroy clears the registrations.
  before_destroy :prevent_destroy_with_allocations, prepend: true
  after_commit :build_public_registration_form, if: :public_registration_just_enabled?
  before_validation :merge_date_time_fields
  before_validation :apply_custom_daily_times
  before_save :ensure_invite_token, if: :invite_only?

  # Validations
  validates_presence_of :title, :start_date, :end_date
  validate :times_have_dates
  validates_inclusion_of :published, in: [ true, false ]
  validates :template, inclusion: { in: TEMPLATE_KEYS }
  validates_numericality_of :cost_cents, greater_than_or_equal_to: 0, allow_nil: true
  validates :title, length: { maximum: 255 }
  validates :abbreviation, length: { maximum: 255 },
    uniqueness: { case_sensitive: false }, allow_blank: true
  validates :pre_title, length: { maximum: 255 }
  validates :pre_date_text, length: { maximum: 255 }
  validates :videoconference_url, length: { maximum: 255 }
  validates :videoconference_label, length: { maximum: 255 }
  validates :videoconference_passcode, length: { maximum: 255 }
  validates :hint_dates, length: { maximum: 255 }
  validates :hint_times, length: { maximum: 255 }
  validates :hint_registration_cost, length: { maximum: 255 }
  validates :discount_code, format: { with: /\A[A-Za-z0-9_-]+\z/, message: "can only contain letters, numbers, hyphens, and underscores" }, allow_blank: true
  validates :ce_timesheet_opens_offset_minutes, inclusion: { in: CE_TIMESHEET_OPENS_OFFSETS.keys }
  validate :end_date_not_before_start_date
  validate :ce_timesheet_closes_after_opening
  validate :registration_form_required_when_publicly_registerable, on: :update
  validate :staff_members_are_unique, on: :update

  # Nested attributes
  accepts_nested_attributes_for :primary_asset, allow_destroy: true, reject_if: :all_blank
  accepts_nested_attributes_for :gallery_assets, allow_destroy: true, reject_if: :all_blank

  # SearchCop
  include SearchCop
  search_scope :search do
    attributes :title, :description
  end

  # Autocomplete (used by the admin "favorite event" picker on user accounts)
  remote_searchable_by :title

  def self.remote_search(query)
    super.reorder(start_date: :desc)
  end

  def remote_search_label
    label = start_date ? "#{title} (#{start_date.to_date.to_fs(:long)})" : title
    { id: id, label: label }
  end

  # Scopes
  # See Featureable, Publishable, TagFilterable, Trendable, WindowsTypeFilterable
  scope :listed, -> { where(invite_only: false) }
  scope :featured, -> { registerable.listed.where(published: true, featured: true) } # overrides Publishable
  scope :publicly_featured, -> { listed.where(published: true, publicly_visible: true, publicly_featured: true) } # overrides Featureable
  scope :registerable, -> { where("registration_close_date IS NULL OR registration_close_date >= ?", Time.current) }
  scope :using_form, ->(form_id) { joins(:event_forms).where(event_forms: { form_id: form_id }).distinct }
  # Events flagged as facilitator trainings (the "TAC" a scholarship recipient
  # attends). Drives the scholarship index's training column.
  scope :facilitator_trainings, -> { where(facilitator_training: true) }
  # Delivery format: self-paced ("On-demand") vs scheduled instructor-led ("Live").
  scope :on_demand, -> { where(on_demand: true) }
  scope :live, -> { where(on_demand: false) }
  # Event kinds a report can narrow to — live trainings, on-demand trainings, and
  # everything that isn't a facilitator training — each as its column conditions.
  KIND_CONDITIONS = {
    "live" => { facilitator_training: true, on_demand: false },
    "on_demand" => { facilitator_training: true, on_demand: true },
    "other" => { facilitator_training: false }
  }.freeze
  KINDS = KIND_CONDITIONS.keys.freeze
  KIND_LABELS = { "live" => "Live trainings", "on_demand" => "On-demand trainings", "other" => "Other events" }.freeze
  # Compact chip labels for the scholarship report's event-type checkboxes, so the
  # checked kinds fit one line of the filter bar.
  KIND_SHORT_LABELS = { "live" => "Live", "on_demand" => "On-demand", "other" => "Other events" }.freeze
  # Events of any of the given kinds; no kinds (or every kind) means every event.
  scope :of_kinds, ->(kinds) {
    kinds = Array(kinds) & KINDS
    next all if kinds.empty? || kinds.size == KINDS.size
    where(id: kinds.map { |kind| Event.where(KIND_CONDITIONS[kind]) }.reduce(:or).select(:id))
  }
  # start_date is a date column, so compare against a date — a Time would be cast
  # to midnight and drop events starting today.
  scope :upcoming, -> { where("start_date >= ?", Date.current) }

  # The on-demand facilitator training an on-demand agreement submission
  # registers the person for (ADR-0002): the published, not-yet-ended on-demand
  # training that started most recently — "this year's" — falling back to the
  # next upcoming one when none has started yet. Never an ended training.
  def self.current_on_demand_facilitator_training
    trainings = where(published: true).facilitator_trainings.on_demand.where(end_date: Time.current..)
    trainings.where(start_date: ..Date.current).order(start_date: :desc).first ||
      trainings.upcoming.order(:start_date).first
  end

  def on_demand_facilitator_training?
    on_demand? && facilitator_training?
  end

  # Which linking scenario a registration for this event maps to (ADR-0002 D2):
  # an on-demand facilitator training shares the agreement path's "on_demand"
  # scenario, a scheduled one is "facilitator_training", and anything else
  # confers no Facilitator affiliation.
  def linking_scenario
    return "non_facilitator_training" unless facilitator_training?

    on_demand? ? "on_demand" : "facilitator_training"
  end

  # Which certificate design this event's completion certificate uses — also the
  # key for its admin-uploaded frame override (Resource.certificate_frame_file):
  # :on_demand (self-paced facilitator training), :training (live facilitator
  # training), or :other (every non-training event).
  def certificate_category
    return :on_demand if on_demand_facilitator_training?
    return :training if facilitator_training?
    :other
  end

  # Event staff whose title names them a facilitator, ordered by name — the roster
  # printed on the CE Confirmation of Attendance certificate. Staff titles are free
  # text, so match "facilitator" case-insensitively rather than on an exact role.
  def facilitator_event_staffs
    event_staffs.ordered_by_name.includes(:person).select { |staff| staff.title.to_s.match?(/facilitator/i) }
  end
  # Events that charge a registration fee (cost_cents may be nil for free ones).
  scope :paid, -> { where("cost_cents > 0") }
  # Events whose start date falls in the given calendar year. Keyed off the year
  # of start_date directly — a date range would miss same-day times on Dec 31,
  # since start_date is a datetime and the range's upper bound is midnight.
  scope :in_year, ->(year) { where("YEAR(start_date) = ?", year.to_i) }

  def self.search_by_params(params)
    stories = is_a?(ActiveRecord::Relation) ? self : all
    stories = stories.search(params[:query]) if params[:query].present?
    stories = stories.sector_names_all(params[:sector_names_all]) if params[:sector_names_all].present?
    stories = stories.category_names_all(params[:category_names_all]) if params[:category_names_all].present?
    stories = stories.windows_type_name(params[:windows_type_name]) if params[:windows_type_name].present?
    stories = stories.using_form(params[:form_id]) if params[:form_id].present?
    stories
  end

  def registration_form
    forms.find_by(event_forms: { role: "registration" })
  end

  def registration_form_ids
    event_forms.registration.pluck(:form_id)
  end

  # Whether a signed-in user should register in one click rather than being
  # routed to the registration form. True when no registration form is linked,
  # or when an admin has explicitly opted members out of the form. A linked form
  # (even one without fields yet) routes signed-in users to the form.
  def one_click_for_signed_in?
    signed_in_one_click_enabled? || registration_form.nil?
  end

  def scholarship_form
    forms.find_by(event_forms: { role: "scholarship" })
  end

  def bulk_payment_form
    forms.find_by(event_forms: { role: "bulk_payment" })
  end

  def continuing_education_form
    forms.find_by(event_forms: { role: "continuing_education" })
  end

  def active_registration_for(person)
    return nil unless person
    event_registrations.active.find_by(registrant_id: person.id)
  end

  def actively_registered?(person)
    active_registration_for(person).present?
  end

  def ended?
    end_date < Time.current
  end

  # Whether the event shows as a full card on the events index. Unpublished
  # events and events that ended more than 12 months ago collapse into the compact
  # archive list instead of taking up a card.
  def shown_as_card?
    published? && end_date >= CARD_ARCHIVE_AGE.ago
  end

  def videoconference_window_open?
    return false unless start_date && end_date
    now = Time.current
    now >= start_date - VIDEOCONFERENCE_JOIN_BUFFER && now <= end_date + VIDEOCONFERENCE_JOIN_BUFFER
  end

  # The drip date on the materialized videoconference callout — nil when there's no
  # callout or its date was cleared, in which case the details unlock immediately.
  def videoconference_details_available_from
    return @videoconference_details_available_from if defined?(@videoconference_details_available_from)
    @videoconference_details_available_from =
      registration_ticket_callouts.builtin.find_by(builtin_key: "videoconference")&.display_from
  end

  # Whether the videoconference connection details may be revealed yet. A drip
  # date gates them until it arrives; with no drip date there's nothing to wait
  # on, so they're available immediately (still subject to the per-registration
  # payment gate in EventRegistration#videoconference_details_visible?).
  def videoconference_details_visible?(now = Time.current)
    from = videoconference_details_available_from
    from.blank? || now >= from
  end

  # The recipients survey lives on the scholarship callout. Memoized so readiness
  # (which runs per registration) hits the callouts once per event, not per row.
  def scholarship_callout
    return @scholarship_callout if defined?(@scholarship_callout)
    @scholarship_callout =
      registration_ticket_callouts.detect { |callout| callout.builtin_key == "scholarship" }
  end

  # The CE hours callout (it carries the CE form). Memoized so the roster's per-row
  # CE certificate checks hit the callouts once per event, not per row.
  def ce_callout
    return @ce_callout if defined?(@ce_callout)
    @ce_callout =
      registration_ticket_callouts.detect { |callout| callout.builtin_key == "ce_hours" }
  end

  # The recipient's form row on the (published) scholarship callout — whatever form
  # an admin links there gates readiness, no special role needed. nil when the
  # callout carries no form or is hidden.
  def recipient_survey_form_link
    return @recipient_survey_form_link if defined?(@recipient_survey_form_link)
    callout = scholarship_callout
    @recipient_survey_form_link =
      if callout && !callout.hidden?
        callout.registration_ticket_callout_forms.min_by { |link| [ link.position || 0, link.id ] }
      end
  end

  def invite_token_matches?(token)
    invite_token.present? && token.present? && ActiveSupport::SecurityUtils.secure_compare(token.to_s, invite_token)
  end

  def reset_invite_link!
    update!(invite_token: self.class.generate_unique_secure_token)
  end

  def registerable?
    !ended? && (registration_close_date.nil? || registration_close_date >= Time.current)
  end

  # The calendar day a training happens on belongs to the event, not to whoever is
  # reading it. Timestamps are stored in UTC, but projecting one onto a day needs a
  # zone, and requests run in the signed-in user's
  # (ApplicationController#set_time_zone_from_user) — so two admins would otherwise
  # derive dates a day apart from the same event. Pinned, for the same reason
  # Membership::TIME_ZONE is.
  #
  # Use these wherever a date is STORED or a verdict ANCHORED (affiliation dates,
  # program status). #event_dates and the sign-in windows deliberately still read in
  # the viewer's zone, since those answer "is it that day for me right now".
  PROGRAM_ZONE = "Pacific Time (US & Canada)".freeze

  def self.program_today = Time.current.in_time_zone(PROGRAM_ZONE).to_date

  def starts_on
    start_date&.in_time_zone(PROGRAM_ZONE)&.to_date
  end

  def ends_on
    end_date&.in_time_zone(PROGRAM_ZONE)&.to_date
  end

  # The day a facilitator affiliation from this training starts. On-demand has no
  # shared training day: it starts when the person is marked attended, and waits on
  # the training's last day until then.
  def facilitator_start_on(marked_attended_on: nil)
    return starts_on unless on_demand_facilitator_training?
    return ends_on || starts_on unless marked_attended_on

    [ [ marked_attended_on, starts_on ].compact.max, ends_on ].compact.min
  end

  def multi_day?
    starts_on.present? && ends_on.present? && ends_on > starts_on
  end

  # How many Pacific calendar days the event spans (inclusive), clamped to 1..5 — drives
  # how many per-day attendance columns the Onboarding tab shows, the same for every viewer.
  def day_count
    return 1 if start_date.blank?

    span = ((ends_on || starts_on) - starts_on).to_i + 1
    span.clamp(1, 5)
  end

  # The calendar dates this event runs, inclusive, capped to day_count. Events store
  # only one start_date/end_date, so multi-day events are assumed to run on
  # consecutive days — the same assumption day_count already makes.
  def event_dates
    return [] if start_date.blank?

    first = start_date.in_time_zone(Time.zone).to_date
    (0...day_count).map { |offset| first + offset }
  end

  # Whether the event actually runs past the last day #event_dates covers — day_count
  # is clamped to 5, so a longer event has no sign-in window, no report column and no
  # sheet row past day 5. Both the attendance report (for staff) and the registrant's
  # own sign-in sheet say so rather than silently stopping.
  def event_dates_truncated?
    return false unless starts_on && ends_on

    ends_on > starts_on + (day_count - 1)
  end

  # A day's start datetime: that date at its own start time when the event sets
  # times per day, otherwise at start_date's time-of-day, in the app zone.
  def daily_start_at(date)
    combine_date_and_time(date, event_day_on(date)&.starts_at || start_date)
  end

  # A day's scheduled end datetime: that date at its own end time when the event
  # sets times per day, otherwise at end_date's time-of-day, in the app zone. Nil
  # when no end time was entered (end_date lands at midnight) — there's no scheduled
  # end to work from, and each caller decides what to do without one.
  def daily_end_at(date)
    day = event_day_on(date)
    return combine_date_and_time(date, day.ends_at) if day

    source = end_date.presence || start_date
    return nil if source.blank?

    time = source.in_time_zone(Time.zone)
    return nil if time.hour.zero? && time.min.zero?

    combine_date_and_time(date, source)
  end

  attr_writer :custom_daily_times

  # Whether this event's days run different hours, each kept as an EventDay.
  def custom_daily_times?
    return ActiveModel::Type::Boolean.new.cast(@custom_daily_times) unless @custom_daily_times.nil?

    event_days.any?(&:persisted?)
  end

  # Whether the days' hours actually differ — when they don't, one time range
  # describes the whole event.
  def varying_daily_times?
    return false unless custom_daily_times?

    event_dates.map { |date| [ daily_start_at(date).strftime("%H:%M"), daily_end_at(date)&.strftime("%H:%M") ] }.uniq.size > 1
  end

  # One EventDay per event date for the edit form, building any day not yet set
  # with the event's own start and end times.
  def event_days_for_form
    event_dates.each.with_index(1).map do |_date, number|
      event_days.find { |day| day.day_number == number } ||
        event_days.build(day_number: number, start_time: start_date_time, end_time: end_date_time)
    end
  end

  # Whether a registrant may start a new sign-in right now: it's an event day and
  # now falls within that day's #attendance_sign_in_window. Sign-out isn't gated by
  # this, since forgetting to sign out is the common failure. With no end time on the
  # event the day stays open to its end rather than never opening at all.
  def attendance_sign_in_open?(at = Time.current)
    date = event_dates.find { |d| d == at.in_time_zone(Time.zone).to_date }
    return false unless date

    attendance_sign_in_window(date)&.cover?(at) || false
  end

  # When sign-in next becomes available — the earliest upcoming day's window opening.
  # Nil once the last day's window has already opened (or passed).
  def next_attendance_sign_in_opens_at(at = Time.current)
    event_dates
      .filter_map { |date| attendance_sign_in_window(date)&.begin }
      .find { |opens_at| opens_at > at }
  end

  # A training day's sign-in window: the timesheet's opening offset applied to that
  # day's start (kept within the day), through the day's end or the timesheet's close.
  # Nil when nothing of the day is left.
  def attendance_sign_in_window(date)
    day_start = daily_start_at(date)
    opens_at = [ day_start + ce_timesheet_opens_offset_minutes.minutes, day_start.beginning_of_day ].max
    closes_at = [ daily_end_at(date) || daily_start_at(date).end_of_day, ce_timesheet_closes_at ].compact.min
    opens_at..closes_at if ce_timesheets_enabled? && opens_at < closes_at
  end

  def ce_timesheet_opens_at
    return if start_date.blank?

    start_date + ce_timesheet_opens_offset_minutes.minutes
  end

  # Whether registrants can sign in/out and edit their own CE timesheet at all.
  # Staff edits on the attendance report aren't gated by this.
  def ce_timesheet_open?(at = Time.current)
    return false unless ce_timesheets_enabled?
    return false if ce_timesheet_opens_at && at < ce_timesheet_opens_at

    !ce_timesheet_closed?(at)
  end

  def ce_timesheet_closed?(at = Time.current)
    ce_timesheet_closes_at.present? && at >= ce_timesheet_closes_at
  end

  def time_title
    "(#{ start_text }) #{ name }"
  end

  # Like time_title but date only — no time or parens — for filter dropdowns.
  def date_title
    start_date ? "#{start_date.to_date.iso8601} — #{name}" : name
  end

  def full_name
    "#{ name } (#{ start_text })"
  end

  def start_text
    start_date.strftime("%Y-%m-%d @ %I:%M %p")
  end

  def name
    title
  end

  # The CE hours callout's admin-edited heading, read from its materialized row's
  # title (that's where the label lives now the ce_hours_details_label column is
  # gone). Falls back to the default so the CE card/mailer never render unlabelled.
  def ce_hours_label
    registration_ticket_callouts.find_by(builtin_key: "ce_hours")&.title.presence || "CE hours"
  end

  # Datetime columns the form edits as separate date and time inputs.
  DATE_TIME_FIELDS = %i[start_date end_date registration_close_date
                        ce_payment_due_deadline ce_timesheet_closes_at payment_due_deadline].freeze

  # Virtual attributes for date/time inputs (Firefox datetime-local compat)
  attr_writer :start_date_date, :start_date_time,
              :end_date_date, :end_date_time,
              :registration_close_date_date, :registration_close_date_time,
              :ce_payment_due_deadline_date, :ce_payment_due_deadline_time,
              :ce_timesheet_closes_at_date, :ce_timesheet_closes_at_time,
              :payment_due_deadline_date, :payment_due_deadline_time

  def start_date_date
    @start_date_date || start_date&.strftime("%Y-%m-%d")
  end

  def start_date_time
    @start_date_time || start_date&.strftime("%H:%M")
  end

  def end_date_date
    @end_date_date || end_date&.strftime("%Y-%m-%d")
  end

  def end_date_time
    @end_date_time || end_date&.strftime("%H:%M")
  end

  def registration_close_date_date
    @registration_close_date_date || registration_close_date&.strftime("%Y-%m-%d")
  end

  def registration_close_date_time
    @registration_close_date_time || registration_close_date&.strftime("%H:%M")
  end

  def ce_payment_due_deadline_date
    @ce_payment_due_deadline_date || ce_payment_due_deadline&.strftime("%Y-%m-%d")
  end

  def ce_payment_due_deadline_time
    @ce_payment_due_deadline_time || ce_payment_due_deadline&.strftime("%H:%M")
  end

  def ce_timesheet_closes_at_date
    @ce_timesheet_closes_at_date || ce_timesheet_closes_at&.strftime("%Y-%m-%d")
  end

  def ce_timesheet_closes_at_time
    @ce_timesheet_closes_at_time || ce_timesheet_closes_at&.strftime("%H:%M")
  end

  def payment_due_deadline_date
    @payment_due_deadline_date || payment_due_deadline&.strftime("%Y-%m-%d")
  end

  def payment_due_deadline_time
    @payment_due_deadline_time || payment_due_deadline&.strftime("%H:%M")
  end

  # Virtual attribute for cost in dollars (converts to/from cost_cents)
  def cost
    return nil if cost_cents.nil?
    cost_cents / 100.0
  end

  def cost=(dollar_amount)
    if dollar_amount.blank?
      self.cost_cents = nil
    else
      dollar_amount = dollar_amount.to_s.gsub(/[^\d.]/, "").to_f
      self.cost_cents = (dollar_amount.to_f * 100).round
    end
  end

  # Virtual attribute for the total CE cost in dollars (converts to/from
  # ce_hours_cost_cents), mirroring #cost.
  def ce_hours_cost
    return nil if ce_hours_cost_cents.nil?
    ce_hours_cost_cents / 100.0
  end

  def ce_hours_cost=(dollar_amount)
    if dollar_amount.blank?
      self.ce_hours_cost_cents = nil
    else
      dollar_amount = dollar_amount.to_s.gsub(/[^\d.]/, "").to_f
      self.ce_hours_cost_cents = (dollar_amount * 100).round
    end
  end

  def discount_amount
    return nil if discount_amount_cents.nil?
    discount_amount_cents / 100.0
  end

  def discount_amount=(dollar_amount)
    if dollar_amount.blank?
      self.discount_amount_cents = nil
    else
      self.discount_amount_cents = (dollar_amount.to_s.gsub(/[^\d.]/, "").to_f * 100).round
    end
  end

  def discount_code?
    discount_code.present? && discount_amount_cents.to_i > 0
  end

  # An event grants CE credit when it offers a positive number of hours. Derived
  # from ce_hours_offered rather than a separate stored flag, so there's a single
  # source of truth.
  def ce_eligible?
    ce_hours_offered.to_f.positive?
  end

  def ce_deadlines?
    ce_eligible? && (ce_hours_request_deadline.present? || ce_payment_due_deadline.present?)
  end

  def scholarship_eligible?
    cost_cents.to_i.positive? || scholarship_form.present?
  end

  def attachable_content_type
    "application/vnd.active_record.event"
  end

  def to_attachable_partial_path
    "events/registration_button"
  end

  def to_trix_content_attachment_partial_path
    "events/registration_button"
  end

  def to_partial_path
    "events/registration_button"
  end

  private

  # Counts reverted payments too, as EventRegistration#deletable? does.
  def prevent_destroy_with_allocations
    return unless allocations_on_registrations?

    errors.add(:base, "This event can't be deleted because its registrations have financial records (payments, scholarships, or the like, including on CE registrations).")
    throw :abort
  end

  def allocations_on_registrations?
    ce_registrations = ContinuingEducationRegistration.where(event_registration_id: event_registrations.select(:id))

    Allocation.where(allocatable_type: "EventRegistration", allocatable_id: event_registrations.select(:id)).exists? ||
      Allocation.where(allocatable_type: "ContinuingEducationRegistration", allocatable_id: ce_registrations.select(:id)).exists?
  end

  def ensure_invite_token
    self.invite_token ||= self.class.generate_unique_secure_token
  end

  def merge_date_time_fields
    DATE_TIME_FIELDS.each { |field| merge_date_time(field) }
  end

  # A time with no date has no day to land on, so it's rejected rather than saved
  # on a made-up date. A field already flagged blank skips the second message.
  def times_have_dates
    DATE_TIME_FIELDS.each do |field|
      next unless send(:"#{field}_date").blank? && send(:"#{field}_time").present?
      next if errors.added?(field, :blank)

      errors.add(field, "needs a date for the time entered")
    end
  end

  def event_day_on(date)
    number = event_dates.index(date)&.succ
    event_days.find { |day| day.day_number == number && day.persisted? } if number
  end

  # Places each submitted day on its date and makes day 1's start and the last
  # day's end the event's own start and end, so listings and reminders match.
  def apply_custom_daily_times
    unless custom_daily_times? && multi_day?
      event_days.each(&:mark_for_destruction)
      return
    end

    dates = event_dates
    event_days.each do |day|
      date = dates[day.day_number - 1]
      date ? day.place_on(date) : day.mark_for_destruction
    end
    sync_start_and_end_with_days
  end

  def sync_start_and_end_with_days
    kept = event_days.reject(&:marked_for_destruction?)
    first_day = kept.find { |day| day.day_number == 1 }
    last_day = kept.find { |day| day.day_number == day_count }
    self.start_date = first_day.starts_at if first_day&.starts_at
    self.end_date = last_day.ends_at if last_day&.ends_at && !event_dates_truncated?
  end

  def merge_date_time(field)
    date_val = send(:"#{field}_date")
    time_val = send(:"#{field}_time")
    self[field] = build_datetime(date_val, time_val)
  end

  # Combine a Date with the time-of-day of a datetime source, in the app zone —
  # e.g. "day 2's date" + "the event's 9:00am start" → that day at 9:00am.
  def combine_date_and_time(date, source)
    time = source.in_time_zone(Time.zone)
    Time.zone.local(date.year, date.month, date.day, time.hour, time.min)
  end

  def build_datetime(date_str, time_str)
    return nil if date_str.blank?
    return Time.zone.parse(date_str) if time_str.blank?
    Time.zone.parse("#{date_str} #{time_str}")
  end

  # Compared by calendar day so an event that starts and ends the same day passes
  # even when no end time was entered (end_date lands at midnight, before the start).
  def end_date_not_before_start_date
    return if start_date.blank? || end_date.blank? || implausible_edited_dates.any?
    return if end_date.to_date >= start_date.to_date

    errors.add(:end_date, "can't be before the start date")
  end

  def ce_timesheet_closes_after_opening
    opens_at = ce_timesheet_opens_at || start_date
    return if ce_timesheet_closes_at.blank? || opens_at.blank?
    return if ce_timesheet_closes_at > opens_at

    errors.add(:ce_timesheet_closes_at, "must be after the timesheet opens")
  end

  def registration_form_required_when_publicly_registerable
    return unless public_registration_enabled?
    return if will_save_change_to_public_registration_enabled?
    return if event_forms.registration.exists?

    errors.add(:public_registration_enabled, "requires a registration form to be selected")
  end

  # The event_staffs unique index catches duplicates already persisted, but two
  # new rows for the same person in one submission both pass the per-record
  # uniqueness check (neither is saved yet) and would hit the index on save.
  def staff_members_are_unique
    person_ids = event_staffs.reject(&:marked_for_destruction?).filter_map(&:person_id)
    return if person_ids.uniq.length == person_ids.length

    errors.add(:base, "A person can only be added to the staff once.")
  end

  def public_registration_just_enabled?
    public_registration_enabled? && saved_change_to_public_registration_enabled?
  end

  def build_public_registration_form
    return if event_forms.registration.exists?

    form_name = title&.match?(/training/i) ? "Extended Event Registration" : "Short Event Registration"
    form = Form.standalone.find_by(name: form_name)
    return unless form

    event_forms.create!(form: form, role: "registration")
  end
end
