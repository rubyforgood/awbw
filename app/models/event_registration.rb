class EventRegistration < ApplicationRecord
  include FilemakerCoded
  include RemoteSearchable
  include Registerable
  include Certifiable
  include Communicable
  include PersonNameSearchable

  filemaker_archived_in FmParticipant

  # Sentinel for the roster's Payment method filter that matches buddy-system
  # registrations (someone_else_will_pay), which isn't an expected_payment_method
  # value. Equals the column name so the meaning is self-evident.
  BUDDY_PAYMENT_FILTER = "someone_else_will_pay".freeze

  belongs_to :registrant, class_name: "Person"
  belongs_to :event
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true
  has_many :comments, -> { newest_first }, as: :commentable, dependent: :destroy
  has_many :event_registration_organizations, dependent: :destroy
  has_many :organizations, through: :event_registration_organizations
  has_many :allocations, as: :allocatable
  has_many :continuing_education_registrations, dependent: :destroy
  has_many :event_attendance_time_entries, dependent: :destroy
  has_many :scholarships, -> { distinct },
    through: :allocations, source: :source, source_type: "Scholarship"
  has_many :checklist_completions, class_name: "EventRegistrationChecklistCompletion", dependent: :destroy
  # Affiliations this registration auto-minted; keep them but drop the link if the
  # registration is deleted (mirrors the FK's on_delete: :nullify).
  has_many :affiliations, dependent: :nullify, inverse_of: :event_registration

  # Event-transfer trail (issue #1944). The FK lives on the incoming record: an
  # "in" points back at the "out" it came from, so an in is identifiable directly
  # (transferred_from_registration_id present) without scanning other rows. The
  # in keeps its own real attendance status; only the out is marked
  # "transferred_out". Chained transfers form a linked list back to the original.
  belongs_to :transferred_from_registration, class_name: "EventRegistration", optional: true
  has_one :transferred_to_registration, class_name: "EventRegistration",
    foreign_key: :transferred_from_registration_id, inverse_of: :transferred_from_registration, dependent: :nullify
  # Set when someone is sent back to the stop they came from: that earlier registration can't
  # link here as a transfer without a loop, so this one records where they went instead.
  belongs_to :returned_to_registration, class_name: "EventRegistration", optional: true
  accepts_nested_attributes_for :comments, allow_destroy: true, reject_if: proc { |attrs| attrs["body"].blank? }
  # Staff correct/add attendance times on the CE edit form; a row with no sign-in
  # time is an untouched blank and dropped.
  accepts_nested_attributes_for :event_attendance_time_entries, allow_destroy: true,
    reject_if: proc { |attrs| attrs["signed_in_at"].blank? }
  # Lets the registration edit form edit the registrant's shout-out text (which
  # lives on the Person) inline, alongside the registration's own shout-out flag.
  accepts_nested_attributes_for :registrant

  before_create :generate_slug
  before_save :capture_pre_transfer_status, if: :becoming_transferred_out?
  before_save :stamp_marked_attended_on, if: -> { will_save_change_to_status? || will_save_change_to_marked_attended_on? }
  after_update :release_scholarships, if: :status_changed_to_cancelled?
  after_update :follow_attendance, if: :attendance_gained_or_lost?
  after_commit :send_cancellation_emails, if: :status_changed_to_cancelled?, unless: :skip_cancellation_emails

  # Set by callers that record an earlier cancellation silently: the spreadsheet importer and an undone transfer.
  attr_accessor :skip_cancellation_emails

  ACTIVE_STATUSES = %w[ registered attended incomplete_attendance ].freeze
  INACTIVE_STATUSES = %w[ cancelled no_show transferred_out ].freeze
  PRE_TRANSFER_OUTCOME_LABELS = { "cancelled" => "Cancelled", "no_show" => "No show", "incomplete_attendance" => "Partial" }.freeze
  PRE_TRANSFER_OUTCOMES = PRE_TRANSFER_OUTCOME_LABELS.keys.freeze
  # Money is tracked apart from attendance: a transferred-out reg left the event but
  # its money stays on the event's books.
  MONEY_STATUSES = (ACTIVE_STATUSES + %w[ transferred_out ]).freeze
  ATTENDANCE_STATUSES = (ACTIVE_STATUSES + INACTIVE_STATUSES).freeze
  # Human labels for each attendance status — the single source of truth for
  # status display (badges, filters, the dashboard breakdown).
  ATTENDANCE_STATUS_LABELS = {
    "registered" => "Registered",
    "attended" => "Attended",
    "incomplete_attendance" => "Partial",
    "cancelled" => "Cancelled",
    "no_show" => "No show",
    "transferred_out" => "Transferred out"
  }.freeze
  # What happened at this event, in display order. Every registration has exactly one
  # (.outcome_for), so these add up to the event's registrations; transfers out and in
  # are counted apart because they overlap them.
  OUTCOME_LABELS = ATTENDANCE_STATUS_LABELS.slice("attended", "incomplete_attendance", "no_show", "cancelled", "registered").freeze

  # What #certificate_available? checks, in words — the admin tooltips spell it out.
  CERTIFICATE_REQUIREMENTS = "the training has ended, the registrant is marked attended, and any scholarship tasks are complete".freeze
  # Sentinel filter value meaning "don't narrow on this dimension" — for a filter
  # that defaults to something specific (the attendees index defaults to attended
  # registrations on trainings, so it needs a way to say "all of them").
  FILTER_ALL = "all".freeze
  # Sentinel filter value for the FK-backed "transferred in" dimension — an
  # incoming reg keeps its own real status, so "transferred in" is a filter (routed
  # through the attendance_status scope to the transfer FK), not a status. (#1944)
  TRANSFERRED_IN_FILTER = "transferred_in".freeze
  # Sentinel filter value for .to_fix: people at an ended event whose attendance still needs recording.
  TO_FIX_FILTER = "to_fix".freeze
  # Attendance-outcome filter options, shared by the registrations index, the
  # attendees index, and the registrant roster so the vocabulary can't drift.
  ATTENDANCE_FILTER_OPTIONS = (
    OUTCOME_LABELS.invert.to_a + [
      [ "To fix", TO_FIX_FILTER ],
      [ "Transferred out", "transferred_out" ],
      [ "Transferred in", TRANSFERRED_IN_FILTER ]
    ]
  ).freeze
  # Event-type filter options, matching the .event_type scope's vocabulary and the
  # report suite's Event type select (events/_event_type_filter), so the same value
  # means the same thing on a report and on the attendees index it drills into.
  EVENT_TYPE_FILTER_OPTIONS = [
    [ "All trainings", "trainings" ],
    [ "Live trainings", "live" ],
    [ "On-demand trainings", "on_demand" ],
    [ "Other events", "other" ]
  ].freeze
  # Payment-situation filter options (the .payment_status scope's vocabulary),
  # shared by the registrants filter bar and the attendees index's applied-filter
  # chips so a value can't be worded one way in the select and another in the chip.
  PAYMENT_STATUS_FILTER_OPTIONS = [
    [ "Due", "unpaid" ],
    [ "Paid", "paid" ],
    [ "Intends to pay", "intends_to_pay" ]
  ].freeze
  # Scholarship funding-source options (the .funder scope's vocabulary), named the
  # way Scholarship.externally_funded / .org_subsidized name the same split. The
  # registrations index and roster offer them as the Funding select, which the
  # revenue and scholarship reports drill into.
  FUNDER_FILTER_OPTIONS = [
    [ "Grant-funded", "external" ],
    [ "Org-subsidized", "awbw" ]
  ].freeze
  # The organization filter value meaning "linked to no organization".
  NO_ORGANIZATION = "none".freeze
  # Scholarship-status filter options (the .scholarship_status scope's vocabulary).
  SCHOLARSHIP_STATUS_FILTER_OPTIONS = [
    [ "All recipients", "yes" ],
    [ "Agreed", "agreed" ],
    [ "Not agreed yet", "not_agreed" ],
    [ "Survey filled out", "survey_done" ],
    [ "Survey not filled out", "survey_not_done" ],
    [ "Tasks complete", "complete" ],
    [ "Tasks not complete", "incomplete" ],
    [ "No scholarship", "no" ]
  ].freeze
  # What #recipient_survey_available? reads, preloaded so a list checks it without per-row queries.
  RECIPIENT_SURVEY_PRELOADS = [
    :scholarships, :event_attendance_time_entries,
    { transferred_from_registration: :scholarships },
    { event: { registration_ticket_callouts: :registration_ticket_callout_forms } }
  ].freeze
  # The ce_status value meaning "never signed up for CE" — the only one that asks
  # about the absence of a CE registration rather than its stage.
  NO_CE = "none".freeze
  # CE-status filter options (the .ce_status scope's vocabulary). Issued/not issued
  # are worded as the certificate's state because they read as overlapping
  # otherwise — one person can match both across two registrations.
  # Approved is every CE an admin hasn't denied, since CE arrives approved.
  CE_STATUS_FILTER_OPTIONS = [
    [ "Registered for CE", "registered" ],
    [ "Requested", "requested" ],
    [ "Not paid yet", "not_paid" ],
    [ "Needs license", "needs_license" ],
    [ "Paid", "paid" ],
    [ "Approved", "approved" ],
    [ "Denied", "denied" ],
    [ "Past payment deadline", "lapsed" ],
    [ "Certificate issued", "issued" ],
    [ "Certificate outstanding", "not_issued" ],
    [ "No CE", NO_CE ]
  ].freeze
  # Login-account filter options (the .account_status scope's vocabulary).
  ACCOUNT_STATUS_FILTER_OPTIONS = [
    [ "No account", "none" ],
    [ "Not invited yet", "not_invited" ],
    [ "Invited", "invited" ],
    [ "Has access", "has_access" ],
    [ "No access", "no_access" ]
  ].freeze
  # Comment filter options (the .comment_status scope's vocabulary).
  COMMENT_STATUS_FILTER_OPTIONS = [
    [ "None", "none" ],
    [ "Present", "present" ],
    [ "Flagged", "flagged" ]
  ].freeze

  # What an admin can record as the status someone held before transferring out.
  STATUS_BEFORE_TRANSFER_LABELS = {
    "registered" => "Registered",
    "incomplete_attendance" => "Partial",
    "no_show" => "No show",
    "cancelled" => "Cancelled"
  }.freeze

  # Manual onboarding checklist steps shown on the event's Onboarding tab. Each is
  # an audited boolean (stored as a row in event_registration_checklist_completions,
  # capturing who completed it and when). The keys double as the param/column keys
  # the toggle endpoint accepts. Adding/removing a step here needs no migration.
  CHECKLIST_STEPS = {
    "set_up_in_mailchimp" => "Mailchimp",
    "set_up_in_cms" => "CMS"
  }.freeze

  # Per-day attendance booleans on event_registrations. Plain (un-audited) columns,
  # only the first event.day_count of them are shown on the Onboarding tab.
  DAY_FIELDS = (1..5).map { |day| "completed_day_#{day}" }.freeze

  # Validations
  validates :registrant_id, uniqueness: { scope: :event_id }
  validates :event_id, presence: true
  validates :status, inclusion: { in: ATTENDANCE_STATUSES }, allow_nil: false
  validates :slug, uniqueness: true, allow_nil: true

  # Scopes
  def self.person_name_join = :registrant
  scope :registrant_name, ->(query, with_requests: false) { by_person_name(query, with_requests:) }
  # Events whose abbreviation or title contains the term — the reports' Event
  # search, carried into the registrations index by their drill-in links.
  scope :event_search, ->(term) {
    like = "%#{sanitize_sql_like(term.to_s.strip)}%"
    where(event_id: Event.where("events.abbreviation LIKE :q OR events.title LIKE :q", q: like).select(:id))
  }
  scope :event_title, ->(event_title) { joins(:event).where("LOWER(events.title LIKE ?)", "%#{event_title}%") }
  scope :active, -> { where(status: ACTIVE_STATUSES) }
  scope :inactive, -> { where(status: INACTIVE_STATUSES) }
  scope :holding_money, -> { where(status: MONEY_STATUSES) }
  scope :attended, -> { where(status: "attended") }
  scope :registrant_ids, ->(ids) { where(registrant_id: ids.to_s.split("-").map(&:to_i)) }
  scope :transferred_in, -> { where.not(transferred_from_registration_id: nil) }
  # Registrations that didn't arrive by transfer. (#1944)
  scope :not_transferred_in, -> { where(transferred_from_registration_id: nil) }
  # At an ended event and still registered or partial: a partial who transferred in should have ended up attended.
  scope :to_fix, -> { where(event_id: Event.where(end_date: ...Time.current).select(:id), status: %w[ registered incomplete_attendance ]) }
  # Transferred out of this event after the given outcome(s) at it.
  scope :transferred_out_after, ->(outcomes) { where(status: "transferred_out", status_before_transfer: outcomes) }
  # An outcome (OUTCOME_LABELS) or a transfer direction. Outcomes match .outcome_for, so a
  # transfer out matches both the outcome it followed and "transferred_out"; the virtual
  # "transferred_in" (an FK-backed dimension, not a status) routes to the transfer scope.
  scope :attendance_status, ->(status) {
    case status.to_s
    when "registered"
      where(status: "registered").or(transferred_out_after(nil)).or(where(status: "transferred_out").where.not(status_before_transfer: PRE_TRANSFER_OUTCOMES))
    when *PRE_TRANSFER_OUTCOMES then where(status: status).or(transferred_out_after(status))
    when TO_FIX_FILTER then to_fix
    when TRANSFERRED_IN_FILTER then transferred_in
    else where(status: status)
    end
  }
  # Registrations on facilitator-training events ("trainings", narrowable to the
  # "live"/"on_demand" delivery formats) vs everything else ("other"); any other
  # value is a no-op so "all events" passes through.
  scope :event_type, ->(type) {
    case type
    when "trainings" then joins(:event).where(events: { facilitator_training: true })
    when "live" then joins(:event).where(events: { facilitator_training: true, on_demand: false })
    when "on_demand" then joins(:event).where(events: { facilitator_training: true, on_demand: true })
    when "other" then joins(:event).where(events: { facilitator_training: false })
    else
      # A comma-separated mix of Event::KINDS (e.g. "live,other"), which the
      # scholarship report's event-type checkboxes drill in with.
      kinds = type.to_s.split(",") & Event::KINDS
      kinds.any? ? where(event_id: Event.of_kinds(kinds).select(:id)) : all
    end
  }
  # Registrations whose event falls in the given calendar year. Uses a subquery
  # (via Event.in_year) so it composes with the other filters without extra joins.
  scope :in_event_year, ->(year) { where(event_id: Event.in_year(year.to_i)) }
  # Registration date range, matched on when the registration was created. Accepts
  # raw "YYYY-MM-DD" filter strings and no-ops on either end when blank/unparseable,
  # so callers can pass params straight through.
  scope :registered_between, ->(start_date, end_date) {
    scope = all
    if (from = parse_filter_date(start_date))
      scope = scope.where(created_at: from.beginning_of_day..)
    end
    if (to = parse_filter_date(end_date))
      scope = scope.where(created_at: ..to.end_of_day)
    end
    scope
  }
  # Where the registrant is on `on` (the event's start date) — work, else home
  # (PersonLocations). Takes any of its LOCATION_FIELDS, and they arrive together
  # in one call so they test the same location row: a registrant working in two
  # states would otherwise match a city from one and the state from the other.
  scope :located_in, ->(on: nil, **filters) {
    resolved = PersonLocations.filters_from(**filters)
    next none if resolved.nil?
    next all if resolved.empty?
    where(registrant_id: PersonLocations.new(all.select(:registrant_id), on:).matching(**resolved).map(&:registrant_id))
  }
  scope :registrant_sector, ->(sector_id) {
    joins(registrant: :sectorable_items)
      .where(sectorable_items: { sector_id: sector_id })
      .distinct
  }
  # Registrant holds an active subscription to the given topic subscription list.
  scope :registrant_topic_subscription, ->(type_id) {
    where(registrant_id: TopicSubscription.active.where(topic_subscription_type_id: type_id).select(:person_id)).distinct
  }
  scope :with_scholarship, -> { where(id: holding_scholarship_ids) }
  scope :scholarship_tasks_completed, -> { with_scholarship_where_tasks(true) }
  scope :scholarship_tasks_incomplete, -> { with_scholarship_where_tasks(false) }
  scope :with_scholarship_where_tasks, ->(completed) { where(id: holding_scholarship_ids(Scholarship.where(tasks_completed: completed))) }
  scope :with_agreed_scholarship, -> { where(id: holding_scholarship_ids(Scholarship.agreement_signed)) }
  # Awarded but not yet agreed to: still pending or asking for support. Declined
  # awards are left out — those recipients already answered.
  scope :with_unagreed_scholarship, -> {
    where(id: holding_scholarship_ids(Scholarship.where(agreement_response_status: %w[pending support_requested])))
  }
  scope :with_undeclined_scholarship, -> { where(id: holding_scholarship_ids(Scholarship.not_declined)) }
  # Recipients whose survey is open to them but not filled out — the ones staff can chase.
  scope :scholarship_survey_outstanding, -> {
    candidates = with_undeclined_scholarship.where(post_survey_completed_at: nil).preload(RECIPIENT_SURVEY_PRELOADS)
    where(id: candidates.select(&:recipient_survey_available?).map(&:id))
  }
  scope :without_scholarship, -> { where.not(id: holding_scholarship_ids) }

  # { id => cents owed on the balance it settles }: a transferred-out reg reads the reg it moved on to.
  def self.billing_due_cents_by_id(ids)
    chains = TransferChains.new(ids)
    billing_ids = ids.index_with { |id| chains.billing_id(id) }
    due = RegistrationBalances.new(billing_ids.values.uniq).due_cents_by_id
    billing_ids.transform_values { |billing_id| due[billing_id] }
  end

  # Registrations holding one of these awards, directly or through any registration
  # earlier in their transfer chain (the SQL side of #effective_scholarships).
  # Unscoped so a filtered relation still walks transfers across events.
  def self.holding_scholarship_ids(scholarships = Scholarship.all)
    ids = Allocation.where(allocatable_type: "EventRegistration", source_type: "Scholarship", source_id: scholarships.select(:id))
      .distinct.pluck(:allocatable_id)
    frontier = ids
    while frontier.any?
      frontier = unscoped.where(transferred_from_registration_id: frontier).where.not(id: ids).pluck(:id)
      ids += frontier
    end
    ids
  end

  scope :scholarship_status, ->(value) {
    case value
    when "yes" then with_scholarship
    when "no" then without_scholarship
    when "agreed" then with_agreed_scholarship
    when "not_agreed" then with_unagreed_scholarship
    when "complete" then scholarship_tasks_completed
    when "incomplete" then scholarship_tasks_incomplete
    when "survey_done" then with_scholarship.where.not(post_survey_completed_at: nil)
    when "survey_not_done" then scholarship_survey_outstanding
    else all
    end
  }
  # Funded vs org-subsidized follow the app-wide split (Scholarship.externally_funded
  # / .org_subsidized): a grant AWBW funded itself counts as subsidy, not
  # external funding, so it lands in the unfunded set alongside grant-less awards.
  scope :with_funded_scholarship, -> { where(id: scholarship_allocatable_ids(Scholarship.externally_funded)) }
  scope :with_unfunded_scholarship, -> { where(id: scholarship_allocatable_ids(Scholarship.org_subsidized)) }
  # EventRegistration ids that a scholarship in the given relation is allocated to.
  def self.scholarship_allocatable_ids(scholarships)
    Allocation
      .where(allocatable_type: "EventRegistration", source_type: "Scholarship", source_id: scholarships.select(:id))
      .select(:allocatable_id)
  end

  def self.parse_filter_date(value)
    return if value.blank?
    Date.parse(value.to_s)
  rescue ArgumentError, TypeError
    nil
  end
  # Funding source of a registrant's scholarship. "awbw" = org-subsidized (no
  # grant, or a grant AWBW funded itself); "external" = grant-funded (drawn from an
  # external funder's grant).
  scope :funder, ->(value) {
    case value
    when "awbw" then with_unfunded_scholarship
    when "external" then with_funded_scholarship
    else all
    end
  }
  # Free-text match on the funder behind a registrant's scholarship: the grant's
  # polymorphic funder (a Person or Organization). Labeled "Funder" in the UI. The
  # param is :funder_name to stay clear of the awbw/external funding-source
  # :funder scope above.
  scope :funder_name, ->(term) {
    return all if term.blank?
    like = "%#{sanitize_sql_like(term.downcase.strip)}%"
    where(<<~SQL.squish, like, like)
      EXISTS (
        SELECT 1 FROM allocations
        INNER JOIN scholarships ON scholarships.id = allocations.source_id
        INNER JOIN grant_periods ON grant_periods.id = scholarships.grant_period_id
        INNER JOIN grants ON grants.id = grant_periods.grant_id
        LEFT JOIN people funder_people
          ON grants.funder_type = 'Person' AND funder_people.id = grants.funder_id
        LEFT JOIN organizations funder_orgs
          ON grants.funder_type = 'Organization' AND funder_orgs.id = grants.funder_id
        WHERE allocations.allocatable_type = 'EventRegistration'
          AND allocations.allocatable_id = event_registrations.id
          AND allocations.source_type = 'Scholarship'
          AND (
            LOWER(CONCAT(funder_people.first_name, ' ', funder_people.last_name)) LIKE ?
            OR LOWER(funder_orgs.name) LIKE ?
          )
      )
    SQL
  }
  # Payment-status filters mirror #paid_in_full? across every stop of a transfer.
  scope :paid_in_full, -> { where(id: billing_due_cents_by_id(ids).select { |_id, due| due.zero? }.keys) }
  scope :not_paid_in_full, -> { where(id: billing_due_cents_by_id(ids).select { |_id, due| due.positive? }.keys) }
  scope :payment_status, ->(value) {
    case value
    when "paid" then paid_in_full
    when "unpaid" then not_paid_in_full
    when "intends_to_pay"
      where(intends_to_pay: true).or(where(id: transferred_in.select(&:intends_to_pay?).map(&:id)))
    else all
    end
  }
  # Filter the roster by payment situation: the expected payment method (the stored
  # form answer, e.g. "Credit card (now)"), or the buddy-system sentinel, which
  # matches registrations where someone else will pay. Surfaced as short-code badges.
  scope :payment_method, ->(value) {
    if value == BUDDY_PAYMENT_FILTER
      where(someone_else_will_pay: true)
    else
      where(expected_payment_method: value)
    end
  }
  # Filter by CE state. All derived (no stored CE status): payment (requested/paid/
  # lapsed) is computed from allocations vs cost like the registration's own payment state;
  # issued/not_issued read the certificate delivery; needs_license is a CE
  # registration sitting on a placeholder license. "registered" adds no condition
  # of its own — the EXISTS alone means "signed up for CE, whatever its state".
  # NO_CE is the one value asking about the absence of a CE registration.
  scope :ce_status, ->(value) {
    paid_sql = <<~SQL.squish
      COALESCE((SELECT SUM(a.amount) FROM allocations a
        WHERE a.allocatable_type = 'ContinuingEducationRegistration'
          AND a.allocatable_id = cer.id), 0) >= cer.cost_cents
    SQL
    # Approval and the reports' counted seam live on ContinuingEducationRegistration.
    # Requested is unpaid CE still counted — the dashboard's CE Due row.
    ce_scope =
      case value
      when "requested" then ContinuingEducationRegistration.counted.unpaid
      when "lapsed" then ContinuingEducationRegistration.approved.lapsed
      when "approved" then ContinuingEducationRegistration.approved
      when "denied" then ContinuingEducationRegistration.denied
      end
    next where(id: ce_scope.select(:event_registration_id)) if ce_scope

    condition =
      case value
      when "registered" then "TRUE"
      when "needs_license" then "pl.number IS NULL"
      when "paid" then paid_sql
      when "not_paid" then "NOT (#{paid_sql})"
      when "issued" then "cer.certificate_sent_at IS NOT NULL"
      when "not_issued" then "cer.certificate_sent_at IS NULL"
      when NO_CE then "TRUE"
      end
    next all if condition.blank?

    # "No CE" is the one value that asks for the absence of a CE registration, so it
    # negates the same EXISTS the others qualify. The license join never drops a row
    # (professional_license_id is NOT NULL), so "registered" and NO_CE are exact
    # complements.
    existence = value == NO_CE ? "NOT EXISTS" : "EXISTS"
    where(<<~SQL.squish)
      #{existence} (
        SELECT 1 FROM continuing_education_registrations cer
        JOIN professional_licenses pl ON pl.id = cer.professional_license_id
        WHERE cer.event_registration_id = event_registrations.id
          AND (#{condition})
      )
    SQL
  }
  scope :comment_status, ->(value) {
    commented = Comment.where(commentable_type: "EventRegistration").select(:commentable_id)
    case value
    when "none" then where.not(id: commented)
    when "present" then where(id: commented)
    when "flagged" then where(id: Comment.where(commentable_type: "EventRegistration", flagged: true).select(:commentable_id))
    else all
    end
  }
  # Free-text match on a registrant's comments — topic or body.
  scope :comment_text, ->(term) {
    return all if term.blank?
    where(id: Comment.where(commentable_type: "EventRegistration").matching(term).select(:commentable_id))
  }
  # Mirrors EventRegistration#account_status (none / has_access / invited /
  # no_access) as a DB filter, joining the registrant's login account. Also
  # supports "not_invited" — an umbrella for everyone who still needs an invite
  # (no account at all, or an account that was never sent a welcome invite),
  # i.e. none ∪ no_access.
  scope :account_status, ->(value) {
    # Guard every subquery against NULL person_id (system/audit users) — a NULL in
    # a NOT IN list makes the whole comparison return no rows.
    with_user = User.where.not(person_id: nil).select(:person_id)
    has_access = User.has_access.where.not(person_id: nil).select(:person_id)
    invited = User.invited.where.not(person_id: nil).select(:person_id)
    case value
    when "none" then where.not(registrant_id: with_user)
    when "has_access" then where(registrant_id: has_access)
    when "invited" then where(registrant_id: invited).where.not(registrant_id: has_access)
    when "no_access" then where(registrant_id: with_user).where.not(registrant_id: has_access).where.not(registrant_id: invited)
    when "not_invited" then where.not(registrant_id: invited).where.not(registrant_id: has_access)
    else all
    end
  }
  # The registrant's organization-LINKING status, not the org's own
  # OrganizationStatus: "linked" = at least one org linked; "unlinked" = none;
  # "pending" = an organization name was submitted but nothing is linked yet (the
  # Pending chip on the roster). Needs the event to resolve its organization-name
  # field ("organization_name").
  # Registrations linked to the given organization — or, given NO_ORGANIZATION,
  # linked to none at all.
  scope :linked_organization, ->(value) {
    linked = EventRegistrationOrganization.select(:event_registration_id)
    next where.not(id: linked) if value.to_s == NO_ORGANIZATION
    where(id: linked.where(organization_id: value))
  }
  scope :organization_linking_status, ->(value, event) {
    linked = EventRegistrationOrganization.select(:event_registration_id)
    case value
    when "linked" then where(id: linked)
    when "unlinked" then where.not(id: linked)
    when "pending", "none"
      answered = org_name_answer_person_ids(event)
      # No organization field on the registration form: nobody could answer it,
      # so every unlinked registration is "No org provided" and none is Pending.
      next(value == "pending" ? none : where.not(id: linked)) if answered.nil?

      scope = value == "pending" ? where(registrant_id: answered) : where.not(registrant_id: answered)
      scope.where.not(id: linked)
    else all
    end
  }

  # People who answered this event's registration form's organization-name field.
  # Nil (not empty) when the form has no such field, so the caller can tell
  # "nobody answered" from "there was nothing to answer".
  def self.org_name_answer_person_ids(event)
    form = event.registration_form
    field = form&.form_fields&.find_by(field_identifier: "organization_name")
    return nil unless field

    FormAnswer.joins(:form_submission)
      .where(form_field_id: field.id, form_submissions: { event_id: event.id, form_id: form.id })
      .where.not(submitted_answer: [ nil, "" ])
      .select(Arel.sql("form_submissions.person_id"))
  end
  # Filter by how many form submissions the registrant made for this event:
  # none, at least one, or more than one.
  scope :submission_status, ->(value, event) {
    submissions = FormSubmission.where(event_id: event.id).where.not(person_id: nil)
    case value
    when "none" then where.not(registrant_id: submissions.select(:person_id))
    when "has" then where(registrant_id: submissions.select(:person_id))
    when "multiple"
      where(registrant_id: submissions.group(:person_id).having("COUNT(*) > 1").select(:person_id))
    else all
    end
  }
  KEYWORD_MATCH_SQL = <<~SQL.freeze
    LOWER(people.first_name) LIKE :term
    OR LOWER(people.legal_first_name) LIKE :term
    OR LOWER(people.last_name) LIKE :term
    OR LOWER(CONCAT(people.first_name, ' ', people.last_name)) LIKE :term
    OR LOWER(CONCAT(people.legal_first_name, ' ', people.last_name)) LIKE :term
    OR LOWER(users.email) LIKE :term
    OR LOWER(people.email) LIKE :term
    OR LOWER(contact_methods.value) LIKE :term
    OR LOWER(addresses.city) LIKE :term
    OR LOWER(addresses.phone) LIKE :term
    OR LOWER(organizations.name) LIKE :term
  SQL
  KEYWORD_OR_REQUESTED_SQL = "#{KEYWORD_MATCH_SQL} OR people.id IN (:requesters)".freeze
  # The grammar every search box in the app shares (ContactSearchable): the words
  # inside an alternative all have to match, and "amy--aisha" keeps either. Each
  # word asks the whole OR block above, so "jones amy" finds Amy Jones the same as
  # "amy jones" — the CONCAT rows are what used to carry that, for one word order.
  scope :keyword, ->(term, with_requests: false) {
    alternatives = ContactSearchable.alternatives(term).map { |value| value.split(/\s+/) }
    next none if alternatives.empty?

    joined = left_joins(registrant: [ :user, :contact_methods, :addresses, { affiliations: [ :organization ] } ])
      .left_joins(registrant: { affiliations: { organization: :addresses } })
    alternatives
      .map { |words|
        words.reduce(joined) { |scope, word| scope.where(*keyword_condition(word, with_requests:)) }
      }
      .reduce(:or)
      .distinct
  }

  def self.keyword_condition(word, with_requests:)
    term = "%#{sanitize_sql_like(word.downcase)}%"
    return [ KEYWORD_MATCH_SQL, { term: } ] unless with_requests

    [ KEYWORD_OR_REQUESTED_SQL, { term:, requesters: ProfileChangeRequest.asking_for_name_or_email(word).select(:person_id) } ]
  end

  # { event_id => { status => count } } from a single grouped query, so callers
  # never round-trip per event. The single-event dashboard reads its own event's
  # slice; the participation report reads every event's at once.
  def self.status_counts_by_event(event_ids)
    where(event_id: event_ids)
      .group(:event_id, :status)
      .count
      .each_with_object({}) do |((event_id, status), count), map|
        (map[event_id] ||= {})[status] = count
      end
  end

  # The one OUTCOME_LABELS key a registration counts under.
  def self.outcome_for(status, status_before_transfer)
    return status unless status == "transferred_out"
    status_before_transfer.in?(PRE_TRANSFER_OUTCOMES) ? status_before_transfer : "registered"
  end

  # { event_id => { outcome => count } }, each registration once, matching the
  # .attendance_status filter.
  def self.outcome_counts_by_event(event_ids)
    where(event_id: event_ids)
      .group(:event_id, :status, :status_before_transfer)
      .count
      .each_with_object({}) do |((event_id, status, status_before_transfer), count), map|
        counts = map[event_id] ||= {}
        outcome = outcome_for(status, status_before_transfer)
        counts[outcome] = counts.fetch(outcome, 0) + count
      end
  end

  # .to_fix registrations counted per event in one query.
  def self.to_fix_counts_by_event(events)
    ended_ids = events.select(&:ended?).map(&:id)
    return {} if ended_ids.empty?

    where(event_id: ended_ids).to_fix.group(:event_id).count
  end

  def self.search_by_params(params, with_requests: false)
    registrations = is_a?(ActiveRecord::Relation) ? self : all
    if params[:registrant_id].present?
      registrations = registrations.where(registrant_id: params[:registrant_id])
    elsif params[:registrant_name].present?
      registrations = registrations.registrant_name(params[:registrant_name].downcase.strip, with_requests:)
    end
    if params[:event_id].present?
      registrations = registrations.where(event_id: params[:event_id])
    elsif params[:event_name].present?
      registrations = registrations.event_title(params[:event_name].downcase.strip)
    end
    if params[:event_search].present?
      registrations = registrations.event_search(params[:event_search])
    end
    if params[:organization_id].present?
      registrations = registrations.linked_organization(params[:organization_id])
    end
    if params[:ce_status].present?
      registrations = registrations.ce_status(params[:ce_status])
    end
    if params[:attendance_status].present?
      registrations = registrations.attendance_status(params[:attendance_status])
    end
    if params[:event_type].present?
      registrations = registrations.event_type(params[:event_type])
    end
    if params[:event_year].present?
      registrations = registrations.in_event_year(params[:event_year])
    end
    if params[:payment_status].present?
      registrations = registrations.payment_status(params[:payment_status])
    end
    if params[:scholarship].present?
      registrations = registrations.scholarship_status(params[:scholarship])
    end
    if params[:funder].present?
      registrations = registrations.funder(params[:funder])
    end
    registrations
  end

  def name
    "(#{ registrant&.full_name }) #{ event.start_date.strftime("%Y-%m-%d @ %I:%M %p") }: #{ event.title }"
  end

  # Link an org a form submission named: the link row, pinned to that submission,
  # noting what the submission wrote onto the org. An org linked after another one
  # already holds the pin is an extra org, so it links unpinned with no note.
  def link_submitted_organization!(organization, submission:, autofill: [])
    link = event_registration_organizations.find_or_create_by!(organization: organization)
    return link if event_registration_organizations.where(form_submission: submission).where.not(id: link.id).exists?

    link.record_form_submission(submission)
    link.record_autofill(autofill)
    link
  end

  def communications_email
    registrant&.preferred_email
  end

  def active?
    status.in?(ACTIVE_STATUSES)
  end

  def cancelled?
    status == "cancelled"
  end

  def holding_money?
    status.in?(MONEY_STATUSES)
  end

  # Cancel this registration. Releasing scholarships and sending cancellation
  # emails hang off the status-change callbacks, so this and every other path to
  # "cancelled" (e.g. the admin edit form's status dropdown) behave identically.
  def cancel!
    update!(status: "cancelled")
  end

  # True once the event has happened and an attendance outcome is on record —
  # attended, partially attended, or a no-show. Cancelled/transferred are not
  # attendance outcomes. (Distinct from #active?, which is about registration
  # standing, and #attended?, which is specifically "fully attended".)
  def attendance_recorded?
    status.in?(%w[ attended incomplete_attendance no_show ])
  end

  # Transferred out to another event. Terminal status, so an out is always
  # identifiable from its status alone. The trail to where the registrant went is
  # history worth keeping, so it blocks deletion.
  def transferred_out?
    status == "transferred_out"
  end

  # Transferred in from another event's registration. Identified by the presence
  # of the back-link (not by status), so an in keeps recording its own real
  # attendance (registered/attended/…) without losing the transfer history.
  def transferred_in?
    transferred_from_registration_id.present?
  end

  # Unlinks a transfer's destination into a standalone registration. Money paid here settled the
  # source's shared balance, so it goes back to the source, along with a scholarship request the transfer moved in.
  def detach_from_transfer!
    source = transferred_from_registration
    return unless source

    # update_columns so the move isn't re-judged as a new allocation against the balance.
    allocations.each { |allocation| allocation.update_columns(allocatable_id: source.id) }
    update!(transferred_from_registration: nil, scholarship_requested: scholarship_requested? && !source.scholarship_requested?)
  end

  # An existing registration that can't take a transfer from source: linking it would fold its own
  # money, or another transfer's balance, into source's shared balance.
  def stands_apart_from_transfer?(source)
    return false if new_record? || self == source || transferred_from_registration_id == source.id

    transferred_in? || allocations.exists?
  end

  # The registrant's partial attendances at other events this one could take a transfer from —
  # each counts as its own registration until it's transferred here.
  def partial_attendances_elsewhere
    return EventRegistration.none if transferred_out?

    EventRegistration.includes(:event).joins(:event)
      .where(registrant_id: registrant_id, status: "incomplete_attendance", events: { on_demand: event.on_demand })
      .where.not(id: id)
      .order("events.start_date")
  end

  # A transferred-out registration whose destination hasn't been recorded yet.
  # Drives the follow-up prompt to create/link the incoming registration.
  def transfer_destination_pending?
    transferred_out? && moved_to_registration.nil?
  end

  # Where a transferred-out registrant went next: the registration they transferred to, or the one they were sent back to.
  def moved_to_registration
    transferred_to_registration || returned_to_registration
  end

  def sent_back? = returned_to_registration_id.present?

  # A transferred-out reg is frozen: its status, attendance, financials, orgs, and
  # shout-out are historical and shouldn't be edited here — only comments and
  # communications stay open. Undo happens through the Manage-transfer flow, not by
  # editing fields. Enforced server-side (params + guards) and surfaced in the UI. (#1944)
  def editing_locked?
    transferred_out?
  end

  # Safe to delete only when removing the record would not orphan financial data
  # or erase history. Allocations tie the registration to a financial source of
  # any kind (payments, scholarships, and others) and have no dependent: :destroy,
  # so a registration with any allocation must be kept — even a reverted payment
  # leaves its (now net-zero) allocation rows. An attendance outcome (attended,
  # partial, or no-show) or a transfer out is likewise history worth keeping.
  # Deleting would also cascade away its CE registrations, so a paid CE blocks too.
  def deletable?
    !allocations.exists? && !ce_allocations? && !attendance_recorded? && !transferred_out?
  end

  def ce_allocations?
    Allocation.where(allocatable_type: "ContinuingEducationRegistration",
                     allocatable_id: continuing_education_registrations.select(:id)).exists?
  end

  # True when the registrant should be granted access to ticket materials
  # (training links, etc.) even though they haven't paid in full yet. Admins
  # flip the `intends_to_pay` flag when someone commits to paying after the
  # deadline so they aren't locked out in the meantime. This does NOT mark the
  # registration as paid — payment status still shows as due.
  #
  # This is the single seam for "may this registrant reach paid content?":
  # any payment-gated resource (the videoconference join link today, recordings
  # or downloads in the future) should gate on this, NOT on `paid_in_full?`.
  # Reporting surfaces (rosters, CSV exports, dashboard metrics) must keep using
  # `paid_in_full?` so they still reflect the real balance owed.
  def payment_access_granted?
    paid_in_full? || intends_to_pay?
  end

  # A transferred-out reg is locked, so a commitment made there still counts here.
  def intends_to_pay?
    super || transferred_from_registration&.intends_to_pay? || false
  end

  # Human-readable payment status for rosters and CSV exports. Assumes the event
  # has a cost — callers show nothing for free events.
  def payment_status_label
    return "Paid" if paid_in_full?
    return "Intends to pay" if intends_to_pay?
    "Due"
  end

  def scholarship?
    # any? (not exists?) so a preloaded :scholarships association is reused
    # instead of firing a per-row query on the registrants roster.
    scholarships.any?
  end

  # The scholarships that designate this registrant a recipient at THIS event: for
  # a transferred-in reg, the awards on the source registration it came from
  # (walking the transfer chain) followed by any added here. The source award's
  # record stays on the source (its dollars count here — see
  # ScholarshipDollarRegistrations), and the recipient responds to each award and
  # completes its tasks from whichever ticket they hold. (#1944)
  def effective_scholarships
    return scholarships.to_a if transferred_from_registration.nil?

    transferred_from_registration.effective_scholarships + scholarships.to_a
  end

  def effective_scholarship
    effective_scholarships.first
  end

  def scholarship_recipient?
    effective_scholarship.present?
  end

  def scholarship_application_completed?
    form = event.scholarship_form
    form.present? && ScholarshipApplication.new(event:, person: registrant).answered?
  end

  # Noun phrase distinguishing a scholarship-requested registration from a
  # standard one in email subjects and notification labels (e.g.
  # "event scholarship registration" vs "event registration"). Driven by the
  # `scholarship_requested` flag, which is set at registration time, so it's
  # reliable when the confirmation email goes out (before any Scholarship
  # record exists).
  def registration_subject_noun
    scholarship_requested? ? "event scholarship registration" : "event registration"
  end

  # A declined award carries no tasks, so it can't hold the certificate or the
  # readiness checklist open.
  def scholarship_tasks_met?
    live = effective_scholarships.reject(&:agreement_declined?)
    return true if live.empty?
    live.all?(&:tasks_completed?)
  end

  # The recipients survey becomes available once the recipient has signed their
  # agreement and the survey has opened — not on scholarship tasks, which can run
  # alongside it. It's what gates the survey's display on the scholarship page, the
  # ticket card, and readiness.
  def recipient_survey_available?
    recipient_survey_agreement_signed? && recipient_survey_open?
  end

  # Opens like the CE form: on its display date when one is set, otherwise once the
  # training has ended and this registrant has signed out.
  def recipient_survey_open?
    link = event.recipient_survey_form_link
    return false unless link
    return !link.dripping? if link.available_from

    signouts_complete?
  end

  # The per-recipient half of the survey gate: every live (undeclined) award signed.
  def recipient_survey_agreement_signed?
    live = effective_scholarships.reject(&:agreement_declined?)
    live.any? && live.all?(&:agreement_signed?)
  end

  # Awards go back and forth (a decline, then a fresh offer — or the reverse), so
  # the newest award speaks for the registration. Reads preloaded scholarships.
  def latest_scholarship
    effective_scholarships.max_by { |scholarship| [ scholarship.created_at, scholarship.id ] }
  end

  # Declined when the newest award is — an older decline is superseded by a newer
  # offer, and a newer decline wins over an older live award.
  def scholarship_declined?
    latest_scholarship&.agreement_declined? || false
  end

  # Display-only: a scholarship is only *shown* as awarded once the recipient has
  # signed the agreement. The record and its allocation exist beforehand (the data
  # is unchanged) — the award is just presented as pending acceptance until signed.
  # Declined awards are skipped, so a partial decline doesn't hide a signed award.
  def scholarship_awarded?
    live = effective_scholarships.reject(&:agreement_declined?)
    live.any? && live.all?(&:agreement_signed?)
  end

  def attended?
    status == "attended"
  end

  # The day the person signed up, in the program's time zone — a transferred-in registration keeps its original's day.
  def registered_on
    return transferred_from_registration.registered_on if transferred_from_registration

    created_at&.in_time_zone(Event::PROGRAM_ZONE)&.to_date
  end

  def facilitator_start_on
    event&.facilitator_start_on(marked_attended_on: (day_marked_attended if attended?))
  end

  def day_marked_attended
    self.class.day_marked_attended(marked_attended_on, created_at)
  end

  # On-demand sign-ups were marked attended on arrival until Nov 24, 2026, so a
  # registration marked before marked_attended_on existed reads its sign-up day.
  def self.day_marked_attended(marked_attended_on, created_at)
    marked_attended_on || created_at&.in_time_zone(Event::PROGRAM_ZONE)&.to_date || Event.program_today
  end

  # Set by the registrant submitting or an admin toggling. Mirrors certificate_sent_at
  # so the roster's readiness reads a plain column with no extra query.
  def post_survey_completed?
    post_survey_completed_at.present?
  end

  def mark_post_survey_completed!(at: Time.current)
    update!(post_survey_completed_at: at)
  end

  def clear_post_survey_completed!
    update!(post_survey_completed_at: nil)
  end

  # The certificate of completion unlocks once the training has happened, the
  # registrant attended, and any scholarship tasks are complete. Issuing a
  # certificate (an admin marking it sent on the roster — the registration's own
  # or the CE one) is itself an affirmation that the registrant completed the
  # training, so it unlocks the certificate too — even when attendance was never
  # tracked.
  def certificate_available?
    return true if certificate_sent? || ce_certificate_issued?

    event.end_date.present? && event.end_date.past? && attended? && scholarship_tasks_met?
  end

  # An invoice (and receipt) only make sense for a paid event — free events have
  # nothing to bill or receipt.
  def invoice_available?
    return transferred_from_registration.invoice_available? if transferred_in?
    event.cost_cents.to_i.positive?
  end

  # A receipt is proof money changed hands, so it's available only once a paid
  # event is settled in full AND at least some of that settlement was an actual
  # payment. A balance cleared purely by scholarship or discount (no money
  # received) gets no receipt — nor does merely intending to pay.
  def receipt_available?
    invoice_available? && remaining_cost.zero? && payment_received?
  end

  # Cost source for the Registerable payment interface: the event's price. A
  # transferred-in reg keeps the price of the event it was bought for. (#1944)
  def cost_cents
    return transferred_from_registration.cost_cents if transferred_in?
    event.cost_cents
  end

  # A transfer keeps one balance: money already on the source counts here, and a
  # balance left over is paid on this reg, so these sums span both. (#1944)
  def allocations_sum
    super + transferred_from_registration&.allocations_sum.to_i
  end

  def payments_sum
    super + transferred_from_registration&.payments_sum.to_i
  end

  def discount_sum
    super + transferred_from_registration&.discount_sum.to_i
  end

  def scholarship_sum
    super + transferred_from_registration&.scholarship_sum.to_i
  end

  def discounted?
    super || transferred_from_registration&.discounted? || false
  end

  def allocated_from(source)
    super + transferred_from_registration&.allocated_from(source).to_i
  end

  def registration_form_submitted?
    form = event.registration_form
    form.present? && event.form_submissions.exists?(person_id: registrant_id, form: form)
  end

  # Registration-form answers are filed under the event they were given at, so a transferred-in
  # registrant who didn't also register at the new event answered on the original.
  def form_answers_registration
    return self if !transferred_in? || registration_form_submitted?

    transferred_from_registration.form_answers_registration
  end

  # The reg the registrant holds now: the latest stop of their transfers once each is recorded.
  def current_registration
    return self unless transferred_out? && moved_to_registration

    moved_to_registration.current_registration
  end

  # The first stop of a transfer chain, whose event prices the shared balance.
  def transfer_origin = transferred_from_registration&.transfer_origin || self

  # The registrations this one was transferred from, nearest first.
  def earlier_stops
    return [] unless transferred_from_registration

    [ transferred_from_registration, *transferred_from_registration.earlier_stops ]
  end

  # The next stop has itself transferred on, so this transfer can only be changed once that one is undone.
  def onward_transfer_recorded?
    transferred_to_registration&.transferred_to_registration.present?
  end

  # A transferred-out reg's balance moved on with the registrant, so it reads paid once the shared balance is.
  def paid_in_full?
    billing = billing_registration
    billing == self ? super : billing.paid_in_full?
  end

  # The balance follows the registrant to the reg they hold now, to the end of a chained transfer.
  def billing_registration = current_registration

  # Money settling this reg's shared balance that sits on the transfer's other registrations.
  def other_transfer_allocations_sum(source_type = nil)
    other_transfer_registrations.sum { |registration| registration.own_allocations_sum(source_type) }
  end

  def other_transfer_ce_paid_cents
    other_transfer_registrations.sum(&:ce_amount_paid_cents)
  end

  # Every other reg sharing this one's balance: the reg it's held on now, and each it was transferred from.
  def other_transfer_registrations
    registrations = [ billing_registration ]
    while (source = registrations.last.transferred_from_registration)
      registrations << source
    end
    registrations - [ self ]
  end

  # Every allocation settling this reg's balance, across the transfer.
  def billing_allocations
    Allocation.where(allocatable_type: self.class.polymorphic_name, allocatable_id: billing_registration_ids)
  end

  def billing_registration_ids
    [ id, *transferred_from_registration&.billing_registration_ids ]
  end

  # The registrant's currently-open attendance entry (signed in, not yet out) for
  # one day, or nil when they're not signed in that day. Drives which sign-in/out
  # button the CE callout shows. Deliberately day-scoped: an entry left open when
  # someone forgets to sign out must not carry into the next training day, where it
  # would block the new day's sign-in and, once closed, bank every hour since. The
  # earlier day is closed separately, through #forgotten_sign_out_entry.
  # Uses the most recent open entry if more than one somehow exists.
  def open_attendance_entry(date = Time.zone.today)
    attendance_entries_on(date).select(&:open?).last
  end

  # A sign-out the registrant forgot on an earlier day: the most recent entry still
  # open from before `date`. Offered on today's callout as its own catch-up button,
  # separate from today's sign-in/out, so the two days can't be confused. Only when
  # #forgotten_sign_out_at has something sensible to stamp — otherwise it's a staff
  # correction on the attendance report, not a one-click fix.
  def forgotten_sign_out_entry(date = Time.zone.today)
    entry = event_attendance_time_entries.chronological
      .select { |candidate| candidate.open? && candidate.attendance_date && candidate.attendance_date < date }
      .last
    entry if entry && forgotten_sign_out_at(entry)
  end

  # The time a forgotten sign-out is stamped with: the scheduled end of the training
  # day it belongs to — what staff wrote on the paper sheet — never "now", which would
  # bank every hour since. Nil when that end isn't after the sign-in (someone signed in
  # after the day was over) or the event has no end time at all, leaving it for staff.
  def forgotten_sign_out_at(entry)
    close_at = event.daily_end_at(entry.attendance_date)
    close_at if close_at && close_at > entry.signed_in_at
  end

  # Whether the registrant is currently signed in (today).
  def signed_in?
    open_attendance_entry.present?
  end

  # This registration's attendance entries for one event day (a Date), in
  # sign-in order — the day's rows on the CE callout and the report.
  def attendance_entries_on(date)
    event_attendance_time_entries.chronological.select { |entry| entry.attendance_date == date }
  end

  # Total completed (signed-out) attendance minutes across all days — the figure the
  # CE certificate gate compares against the awarded hours. Open entries contribute
  # nothing until they're signed out.
  def attendance_minutes_total
    event_attendance_time_entries.sum { |entry| entry.duration_minutes.to_i }
  end

  # Whether the training's sign-in/out phase is finished for this registrant: the
  # event has ended and no attendance entry is still open. Opens a dateless CE form
  # (see RegistrantCeForm) and recipients survey.
  def signouts_complete?
    event.ended? && event_attendance_time_entries.none?(&:open?)
  end

  # Whether the CE callout's post-training form requirement is satisfied: no form
  # is attached to the CE callout, or the attached form has been completed. A
  # completed form is a prerequisite for the CE certificate (see
  # ContinuingEducationRegistration#certificate_available?).
  def ce_form_requirement_met?
    ce_form = RegistrantCeForm.new(self)
    ce_form.form.nil? || ce_form.complete?
  end

  # CE is now tracked as one or more ContinuingEducationRegistration records,
  # each against a professional license. These aggregate across them so callers
  # (callouts, onboarding, CSV) read a single registration-level figure.
  # `ce_registered?` is whether a CE registration record actually exists —
  # the readers below key off the record(s).
  def ce_registered?
    if ce_registrations_in_memory?
      return continuing_education_registrations.any?
    end
    continuing_education_registrations.exists?
  end

  def ce_hours_total
    if ce_registrations_in_memory?
      return continuing_education_registrations.sum { |c| c.hours.to_d }
    end
    continuing_education_registrations.sum(:hours)
  end

  # A short label summarizing the registrant's CE credit standing, matching the
  # ce_status filter buckets. Nil when CE wasn't requested, so callers can render
  # a placeholder. "Needs license" takes precedence (it's the actionable state),
  # then certificate issuance, then payment.
  def ce_status_label
    return unless ce_registered?
    return "Needs license" unless ce_license_provided?
    return "Issued" if continuing_education_registrations.all? { |c| c.certificate_sent_at.present? }
    return "Paid" if ce_paid_in_full?
    "Requested"
  end

  def ce_amount_owed_cents
    if ce_registrations_in_memory?
      return continuing_education_registrations.sum { |c| c.cost_cents.to_i }
    end
    continuing_education_registrations.sum(:cost_cents)
  end

  # Outstanding CE balance across this registration's CE registrations — cost net
  # of payments/discounts, floored at zero. The "$X due" the registrant still owes;
  # drops to zero once paid. remaining_cost is computed (not a column), so this sums
  # in Ruby.
  def ce_amount_due_cents
    continuing_education_registrations.sum { |c| c.remaining_cost }
  end

  # CE overage across this registration's CE registrations — cents allocated beyond
  # cost, summed. Positive when a CE payment needs reconciling; 0 otherwise.
  def ce_over_allocation_cents
    continuing_education_registrations.sum { |c| c.over_allocation_cents }
  end

  # CE cash collected across this registration's CE registrations (payments only,
  # excluding discounts) — the CE analogue of payments_sum, for revenue reporting.
  def ce_amount_paid_cents
    continuing_education_registrations.sum { |c| c.payments_sum }
  end

  # True only when every CE registration has a known license number on file.
  def ce_license_provided?
    return false unless ce_registered?

    continuing_education_registrations.all? { |c| c.professional_license&.number_known? }
  end

  # True when CE is registered and every CE registration's certificate has been
  # issued (sent) — the terminal state of the CE lifecycle. Each reg certifies its
  # own CE records now; after a transfer the hours ride on the destination reg's
  # own record, so there's no cross-reg set to consult. (#1944)
  def ce_certificate_issued?
    return false unless continuing_education_registrations.any?

    continuing_education_registrations.all? { |c| c.certificate_sent_at.present? }
  end

  # Every CE registration's certificate is available (on its own or because it was
  # marked issued). Reads the preloaded CE records.
  def ce_certificate_available?
    continuing_education_registrations.any? && continuing_education_registrations.all?(&:certificate_available?)
  end

  # Issuing keeps an existing issued date — it's printed on the certificate.
  def mark_certificate_issued!(issued)
    update!(certificate_sent_at: issued ? certificate_sent_at || Time.current : nil)
  end

  # Writes certificate_sent_at on each CE registration, so it stays in sync with the CE
  # edit page; a licence already issued keeps its date, which feeds its yearly CE hours.
  def mark_ce_certificate_issued!(issued)
    continuing_education_registrations.each do |c|
      c.update!(certificate_sent_at: issued ? c.certificate_sent_at || Time.current : nil)
    end
  end

  # True when the full CE amount due is paid across the whole transfer chain — every
  # CE registration on this reg and on the reg(s) it transferred in from. After a
  # transfer the money splits (the origin keeps a paid stub, this reg's live record
  # carries the remaining balance), so a partly-paid balance riding forward still
  # reads as unpaid. A chain with no CE anywhere isn't CE-registered, so it's not paid.
  def ce_paid_in_full?
    chain = continuing_education_registrations_across_transfers
    chain.any? && chain.all?(&:paid_in_full?)
  end

  # The CE callout gate: none of this reg's CE is denied, and every CE across the
  # transfer chain is paid, intends to pay, or still before its CE payment deadline.
  # Denial is judged here only — the origin's paid stub is never certified.
  def ce_access_granted?
    chain = continuing_education_registrations_across_transfers
    ce_approved? && chain.all?(&:callout_access_granted?)
  end

  # A CE balance still due that the registrant has said they'll pay — the roster's CE note.
  def ce_intends_to_pay?
    !ce_paid_in_full? && continuing_education_registrations.any?(&:intends_to_pay?)
  end

  def ce_approved?
    continuing_education_registrations.any? && !ce_denied?
  end

  def ce_denied?
    continuing_education_registrations.any?(&:denied?)
  end

  # Whether the attendance sign-in sheet is open to this registrant. Deliberately
  # any-of, not the all-of ce_paid_in_full? the status badge uses: each CE
  # registration that's paid or intends to pay and not denied gets its own sheet, and they all
  # record the same hours in the same room, so one such licence is enough to justify
  # writing those hours down. Someone part-way through paying for a second licence
  # keeps signing in for the first. Events can switch timesheets off entirely.
  def ce_attendance_available?
    return false unless event&.ce_timesheets_enabled?

    continuing_education_registrations.any?(&:access_granted?)
  end

  # License numbers on file across this registration's CE registrations.
  def ce_license_numbers
    continuing_education_registrations.filter_map { |c| c.professional_license&.number }
  end

  # This reg's CE registrations plus those of every reg it transferred in from, so
  # CE money can be read across the whole transfer chain — the origin's paid stub
  # and this reg's live record together (see TransferContinuingEducation, #1944).
  def continuing_education_registrations_across_transfers
    own = continuing_education_registrations.to_a
    return own unless transferred_in?

    own + transferred_from_registration.continuing_education_registrations_across_transfers
  end

  # Read CE registrations from the in-memory collection rather than the DB when
  # it's already loaded or this registration isn't persisted (e.g. the unsaved
  # sample-ticket preview builds CE registrations without saving).
  def ce_registrations_in_memory?
    continuing_education_registrations.loaded? || new_record?
  end

  def joinable?
    active? && payment_access_granted? && event.videoconference_window_open?
  end

  # Whether this registrant may see the videoconference connection details yet
  # (join link, meeting ID, passcode) — on the ticket, the videoconference page,
  # and in calendar entries. Gated on payment access (paid or intends to pay) AND
  # the event being within a week of starting, so the link isn't shared early.
  # Distinct from #joinable?, which is the tight 30-minute "click to join now"
  # window for the live link.
  def videoconference_details_visible?
    payment_access_granted? && event.videoconference_details_visible?
  end

  # Bucket the registrant's login account into one of four states for the bulk
  # reminder filters. Precedence matters: a confirmed, unlocked, active account
  # has access regardless of when it was invited; a still-pending account counts
  # as "invited" only while it hasn't gained access. Returns one of
  # "none", "has_access", "invited", "no_access".
  def account_status
    account = registrant&.user
    return "none" if account.nil?
    return "has_access" if account.has_access?
    return "invited" if account.invited?
    "no_access"
  end

  def attendance_status_label
    return "—" if status.blank?
    ATTENDANCE_STATUS_LABELS.fetch(status, status.humanize)
  end

  # Status label for reporting (CSV exports), annotated when the registration
  # transferred in — an incoming reg keeps its own status, so the transfer trail
  # would otherwise be invisible in exports.
  def attendance_status_report_label
    label = attendance_status_label
    label = "#{pre_transfer_outcome_label} → #{label}" if pre_transfer_outcome_label
    label = "#{label} (transferred in)" if transferred_in?
    label
  end

  # The attendance outcome a transferred-out reg had before it left, so a no-show
  # or partial attendance stays on record after the status becomes transferred_out.
  def pre_transfer_outcome_label
    PRE_TRANSFER_OUTCOME_LABELS[status_before_transfer] if transferred_out?
  end

  # The completion record for a checklist step, or nil. Reads from the loaded
  # association so the Onboarding matrix can preload completions and avoid N+1.
  def checklist_completion_for(step)
    checklist_completions.detect { |completion| completion.step == step.to_s }
  end

  def checklist_step_completed?(step)
    checklist_completion_for(step).present?
  end

  def day_completed?(day)
    DAY_FIELDS.include?("completed_day_#{day}") && public_send("completed_day_#{day}")
  end

  # How many of the event's in-range days (the first event.day_count of them) are
  # marked complete on this registration.
  def completed_day_count
    DAY_FIELDS.first(event.day_count).count { |field| public_send(field) }
  end

  # The completed_day_* flags to set on a destination registration when this
  # registration transfers into an event with `dest_day_count` days. Normally a
  # straight per-day carry (day N here → day N there). When this event had more
  # days than the destination, its later completed days have no matching day
  # there, so they compress to the front: the destination is marked from day 1 up
  # to however many were complete here, capped at its own day count — no
  # completion falls off the end. (#2384)
  def day_completion_carried_to(dest_day_count)
    overflow = event.day_count > dest_day_count
    filled = [ completed_day_count, dest_day_count ].min
    DAY_FIELDS.each_with_index.to_h do |field, index|
      completed = index < dest_day_count && (overflow ? index < filled : self[field])
      [ field, completed ]
    end
  end

  # The attendance status implied purely by how many days are marked complete:
  # none → registered, all → attended, some-but-not-all → incomplete_attendance.
  # (A one-day event has no partial state: 0 → registered, 1 → attended.)
  def attendance_status_for_days
    completed = completed_day_count
    return "registered" if completed.zero?
    return "attended" if completed >= event.day_count
    "incomplete_attendance"
  end

  # Realign the attendance status to match the completed-day count after a day
  # checkbox is toggled on the Onboarding matrix. Only auto-managed while the
  # registration is in an active status — cancelled and no_show are deliberate
  # manual states we never override by toggling a day. Returns true if the status
  # actually changed.
  def sync_attendance_status_to_days!
    return false unless status.in?(ACTIVE_STATUSES)
    derived = attendance_status_for_days
    return false if derived == status
    update!(status: derived)
    true
  end

  # The organizations linked to THIS registration, as of the training date — the
  # same verdict the dashboard, the org profile and the annual report show. Deduped
  # by verdict, and unlike the registrant-wide rollup it ignores affiliations to
  # other organizations.
  def program_statuses
    reference_date = event&.starts_on
    organizations.map { |organization| organization.facilitator_program_status(as_of: reference_date) }
                 .uniq(&:status)
  end

  remote_searchable_by_registrant(
    association_joins: [ :registrant, :event ],
    preloads: [ :registrant, :event ]
  )

  def remote_search_label
    {
      id: id,
      label: "#{registrant.full_name_noting_deceased} - #{event.title} (##{id}#{remote_search_status_hint})"
    }
  end

  private

  def remote_search_status_hint
    return "" if active?

    ", #{attendance_status_label.downcase}"
  end

  def generate_slug
    loop do
      self.slug = SecureRandom.urlsafe_base64(16)
      break unless self.class.exists?(slug: slug)
    end
  end

  def status_changed_to_cancelled?
    saved_change_to_status? && status == "cancelled"
  end

  # Marking a training registration attended creates its facilitator affiliations;
  # taking it back removes them (ADR-0003 D6e). A transfer out keeps them: the
  # affiliation moves with the transfer (D6d).
  def attendance_gained_or_lost?
    saved_change_to_status? && !transferred_out? && (attended? || status_before_last_save == "attended")
  end

  def follow_attendance
    AffiliationServices::FollowAttendance.call(registration: self)
  end

  def becoming_transferred_out?
    will_save_change_to_status? && status == "transferred_out"
  end

  def stamp_marked_attended_on
    return self.marked_attended_on = nil unless attended?

    self.marked_attended_on = Event.program_today unless will_save_change_to_marked_attended_on?
  end

  # Remember the status held just before a reg is transferred out, so a later
  # transfer back to this event can restore it rather than leaving it "out". (#1944)
  def capture_pre_transfer_status
    self.status_before_transfer = status_was
  end

  # On cancellation, release any awarded scholarship back to its grant by zeroing
  # the amount (Scholarship#sync_allocation_amount zeroes the allocation to match).
  # scholarship_requested is left set on purpose: reactivating won't re-award, but
  # the registration should still reflect that a scholarship was requested.
  def release_scholarships
    scholarships.each { |scholarship| scholarship.update!(amount_cents: 0) }
  end

  def send_cancellation_emails
    email = registrant&.preferred_email
    return if email.blank?

    NotificationServices::CreateNotification.call(
      noticeable: self,
      person: registrant,
      kind: "event_registration_cancelled",
      recipient_role: :person,
      recipient_email: email,
      notification_type: 1
    )

    programs_email = Setting.programs_email
    # No staff FYI without a configured programs mailbox (e.g. dev/seed with no
    # address env var); the registrant notice above still goes out.
    return if programs_email.blank?

    NotificationServices::CreateNotification.call(
      noticeable: self,
      kind: "event_registration_cancelled_fyi",
      recipient_role: :admin,
      recipient_email: programs_email,
      notification_type: 1
    )
  end
end
