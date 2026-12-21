class Affiliation < ApplicationRecord
  self.inheritance_column = nil

  include Communicable
  include FilemakerCoded
  filemaker_archived_in FmProject, FmPersonnel, FmPeopleToOrganization

  TYPE_JOB = "job".freeze
  TYPE_FACILITATOR = "facilitator".freeze
  TYPES = [ TYPE_JOB, TYPE_FACILITATOR ].freeze

  FACILITATOR_LABEL = "Facilitator".freeze
  DATE_RANGE = Date.new(1900, 1, 1)..Date.new(2100, 12, 31)
  ORGANIZATION_STATUS_COMMENT_TOPIC = "Status".freeze

  # Status taxonomy shown as a chip on each person's row, in display order.
  STATUSES = %w[ Active Upcoming Inactive ].freeze
  # Filter-only value combining the two current-or-future statuses — never a chip,
  # since one affiliation is only ever Active or Upcoming, not both.
  ACTIVE_OR_UPCOMING = "Active & Upcoming".freeze
  # Options offered by the attendees index's Affiliation status filter.
  FILTER_STATUSES = [ "Active", "Upcoming", ACTIVE_OR_UPCOMING, "Inactive" ].freeze

  belongs_to :organization, inverse_of: :affiliations
  belongs_to :person, touch: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true
  # Which of the organization's addresses this person is affiliated with (optional).
  belongs_to :organization_address, class_name: "Address", optional: true
  # The registration that auto-minted this affiliation, when it came from one. NULL
  # for manually/historically created rows — reconciliation only sweeps rows that
  # have this link.
  belongs_to :event_registration, optional: true, inverse_of: :affiliations

  # Set by a caller that supplied `inactive` deliberately (the standalone editor's
  # checkbox, or a nested row whose end date the admin just changed). Re-submitting
  # the value it already holds isn't a change, so without this the date rule below
  # would quietly undo a hand-set flag on the next date edit. Cast because it
  # arrives from a form as "0"/"1", and "0" is truthy in Ruby.
  attr_reader :inactive_supplied

  def inactive_supplied=(value)
    @inactive_supplied = ActiveModel::Type::Boolean.new.cast(value)
  end

  has_many :comments, -> { newest_first }, as: :commentable, dependent: :destroy

  def save_index_note(body)
    note = comments.newest_first.first
    return note.update!(body: body.to_s) if note

    comments.create!(body: body) if body.present?
  end

  # A communication logged on an affiliation is addressed to the affiliated person.
  def communications_email
    person&.preferred_email
  end
  accepts_nested_attributes_for :comments, allow_destroy: true, reject_if: proc { |attrs| attrs["body"].blank? }

  # Validations
  validates_presence_of :organization_id
  validates :type, presence: true, inclusion: { in: TYPES }
  validates :title, length: { maximum: 255 }
  validate :organization_address_belongs_to_organization
  validate :job_title_is_not_facilitator_label
  validate :edited_dates_have_plausible_years

  # Not flagged inactive and not past its end date. Includes affiliations whose
  # start_date is still in the future (e.g. a Facilitator affiliation dated to an
  # upcoming training) — they are "pending" but counted here. Use this for
  # "active or not-yet-started" checks (e.g. registration dedup); use `active` for
  # genuinely-current rows.
  scope :active_or_pending, -> {
    where(inactive: false)
      .where("affiliations.end_date IS NULL OR affiliations.end_date >= ?", Date.current)
  }

  # Genuinely active *now*: not flagged inactive, already started (no future
  # start), and not past its end date. A future-start row is Upcoming, not Active.
  # Delegates to with_status so the SQL lives in one place, the way #active?
  # delegates to #status_on.
  scope :active, -> { with_status("Active") }

  # Affiliations that overlapped a given date, judged purely by their start/end
  # dates rather than the cached `inactive` flag (which reflects "now"). Use this
  # when a view must reflect a fixed point in time — e.g. the event dashboard
  # reporting organizations as they stood at the time of the event, so the
  # numbers don't drift as affiliations end after the fact.
  scope :active_by_date_on, ->(date) {
    where("affiliations.start_date IS NULL OR affiliations.start_date <= ?", date)
      .where("affiliations.end_date IS NULL OR affiliations.end_date >= ?", date)
  }

  scope :facilitators, -> { where(type: TYPE_FACILITATOR) }
  scope :jobs, -> { where(type: TYPE_JOB) }

  # Admin affiliations index filter options (label => param value).
  INDEX_KINDS = { "Facilitator (FA)" => "facilitator", "Job (JA)" => "job", "Job, untitled" => "untitled" }.freeze
  INDEX_SOURCES = {
    "FileMaker Personnel (FA)" => "fm_personnel",
    "FileMaker people to organizations (JA)" => "fm_people_to_organizations",
    "Any FileMaker code" => "filemaker",
    "Made by a training" => "registration",
    "Entered by hand" => "manual"
  }.freeze
  ZERO_LENGTH = "Zero-length".freeze
  INDEX_STATUSES = (FILTER_STATUSES + [ ZERO_LENGTH ]).freeze
  INDEX_YES_NO = { "Yes" => "yes", "No" => "no" }.freeze
  INDEX_REGIONS = { "LA County" => "la_county" }.freeze

  scope :of_kind, ->(kind) {
    case kind
    when "facilitator" then facilitators
    when "job" then jobs
    when "untitled" then jobs.where(title: nil)
    else all
    end
  }

  # Name/email text, a person's or organization's FileMaker code, or the affiliation's own
  # portal id. Person/org portal ids are left out because a person and an organization can share one.
  scope :matching_name, ->(query, with_requests: false) {
    query = query.to_s.strip
    matches = where(person_id: Person.matching_name_email(query, with_requests:).select(:id))
      .or(where(organization_id: Organization.search(query).select(:id)))
    matches = matches.or(where(id: query)) if query.match?(/\A\d+\z/)
    next matches unless FilemakerCoded.code_shaped?(query)

    matches.or(where(person_id: Person.with_filemaker_code(query).select(:id)))
      .or(where(organization_id: Organization.with_filemaker_code(query).select(:id)))
  }

  scope :matching_comments, ->(query) {
    like = "%#{sanitize_sql_like(query)}%"
    where(id: Comment.where(commentable_type: name)
                     .where("comments.body LIKE :q OR comments.topic LIKE :q", q: like)
                     .select(:commentable_id))
  }

  scope :with_comments, ->(present) {
    ids = Comment.where(commentable_type: name).select(:commentable_id)
    present ? where(id: ids) : where.not(id: ids)
  }

  scope :with_address, ->(present) {
    present ? where.not(organization_address_id: nil) : where(organization_address_id: nil)
  }

  scope :person_has_registrations, ->(present) {
    ids = EventRegistration.where.not(registrant_id: nil).select(:registrant_id)
    present ? where(person_id: ids) : where.not(person_id: ids)
  }

  # Its own linked registration's event, or a facilitator training the person didn't drop
  # whose registration links this organization — whichever registration the row is tied to.
  scope :trained_at_event, ->(event_id) {
    registered_here = EventRegistrationOrganization.joins(:event_registration)
      .merge(EventRegistration.active)
      .where(event_registrations: { event_id: Event.facilitator_trainings.where(id: event_id).select(:id) })
      .where("event_registrations.registrant_id = affiliations.person_id")
      .where("event_registration_organizations.organization_id = affiliations.organization_id")
    where(event_registration_id: EventRegistration.where(event_id:).select(:id))
      .or(where(registered_here.arel.exists))
  }

  def self.trained_in_year(year)
    first = Date.new(year.to_i)
    trained_at_event(Event.facilitator_trainings.where(start_date: first.beginning_of_day..first.end_of_year.end_of_day).select(:id))
  end

  def self.training_event_choices
    linked = EventRegistration.where(id: where.not(event_registration_id: nil).select(:event_registration_id)).select(:event_id)
    Event.facilitator_trainings.or(Event.where(id: linked)).order(start_date: :desc)
  end

  INDEX_IMPORT_ACTIONS = {
    "Created it" => "created",
    "Linked existing" => "linked",
    "Didn't touch" => "untouched"
  }.freeze

  scope :with_personnel_import_note, -> {
    where(id: Comment.where(commentable_type: name, topic: AffiliationServices::PersonnelImportNote::COMMENT_TOPIC)
                     .select(:commentable_id))
  }

  scope :created_by_personnel_import, -> {
    where(id: Ahoy::Event.where(name: AffiliationServices::PersonnelImportNote::CREATE_EVENT, resource_type: name)
                         .where("JSON_UNQUOTE(JSON_EXTRACT(ahoy_events.properties, '$.source')) IN (?)",
                                AffiliationServices::PersonnelImportNote::SOURCES)
                         .select(:resource_id))
  }

  scope :personnel_import_action, ->(action) {
    case action
    when "created" then created_by_personnel_import
    when "linked" then with_personnel_import_note.where.not(id: created_by_personnel_import.select(:id))
    when "untouched" then where.not(id: with_personnel_import_note.select(:id))
    else all
    end
  }

  scope :personnel_import_end_source, ->(source) {
    key = AffiliationServices::PersonnelImportNote::END_SOURCES.keys.find { |candidate| candidate.to_s == source.to_s }
    next none unless key

    phrase = AffiliationServices::PersonnelImportNote.end_phrase(key)
    where(id: Comment.where(commentable_type: name, topic: AffiliationServices::PersonnelImportNote::COMMENT_TOPIC)
                     .where("comments.body LIKE ?", "%#{sanitize_sql_like(phrase)}%")
                     .select(:commentable_id))
  }

  scope :from_source, ->(source) {
    case source
    when "fm_personnel" then with_code_in_archive(FmPersonnel)
    when "fm_people_to_organizations" then with_code_in_archive(FmPeopleToOrganization)
    when "filemaker" then where.not(filemaker_code: nil)
    when "registration" then where.not(event_registration_id: nil)
    when "manual" then where(filemaker_code: nil, event_registration_id: nil)
    else all
    end
  }

  # The facilitator rows the yearly counts read: started, and not zero-length.
  scope :counted, -> { facilitators.where.not(start_date: nil).with_duration }

  scope :active_in_year, ->(year) {
    first = Date.new(year.to_i)
    counted.where(start_date: ..first.end_of_year)
      .where("affiliations.end_date IS NULL OR affiliations.end_date >= ?", first)
  }

  # Every affiliation of the people whose first counted facilitator affiliation started this year.
  scope :first_facilitator_in_year, ->(year) {
    first = Date.new(year.to_i)
    newcomers = unscoped.counted.group(:person_id)
      .having("MIN(affiliations.start_date) BETWEEN ? AND ?", first, first.end_of_year)
      .select(:person_id)
    where(person_id: newcomers)
  }

  scope :in_region, ->(region) {
    region == "la_county" ? where(organization_id: Address.organizations_in_la_county) : all
  }

  scope :with_index_status, ->(status) { status == ZERO_LENGTH ? zero_length : with_status(status) }

  scope :in_year, ->(column, year) {
    first = Date.new(year.to_i)
    where(column => first..first.end_of_year)
  }

  def self.search_by_params(params, with_requests: false)
    yes = ->(key) { params[key] == "yes" }
    results = all
    results = results.where(person_id: params[:person_id]) if params[:person_id].present?
    results = results.where(organization_id: params[:organization_id]) if params[:organization_id].present?
    results = results.of_kind(params[:kind]) if params[:kind].present?
    results = results.with_index_status(params[:status]) if params[:status].present?
    results = results.in_year(:start_date, params[:start_year]) if params[:start_year].to_s.match?(/\A\d{4}\z/)
    results = results.in_year(:end_date, params[:end_year]) if params[:end_year].to_s.match?(/\A\d{4}\z/)
    results = results.active_in_year(params[:active_year]) if params[:active_year].to_s.match?(/\A\d{4}\z/)
    results = results.in_region(params[:region]) if params[:region].present?
    results = results.first_facilitator_in_year(params[:first_year]) if params[:first_year].to_s.match?(/\A\d{4}\z/)
    results = results.matching_name(params[:query], with_requests:) if params[:query].present?
    results = results.matching_comments(params[:comment_text]) if params[:comment_text].present?
    results = results.with_filemaker_code(params[:filemaker_code]) if params[:filemaker_code].present?
    results = results.with_comments(yes.call(:comments)) if params[:comments].present?
    results = results.with_address(yes.call(:address)) if params[:address].present?
    results = results.where(primary_contact: yes.call(:primary)) if params[:primary].present?
    results = results.from_source(params[:source]) if params[:source].present?
    results = results.person_has_registrations(yes.call(:registrations)) if params[:registrations].present?
    results = results.trained_at_event(params[:trained_at]) if params[:trained_at].present?
    results = results.trained_in_year(params[:trained_year]) if params[:trained_year].to_s.match?(/\A\d{4}\z/)
    results = results.personnel_import_action(params[:import]) if params[:import].present?
    results = results.personnel_import_end_source(params[:end_source]) if params[:end_source].present?
    results
  end

  # SQL twin of #zero_length? — a row that starts and ends on the same day, and so
  # records no facilitation (ADR-0001 D8a). `with_duration` is its complement: an
  # unstarted or genuinely-spanning row. Kept in lock-step with the predicate by an
  # executable agreement spec.
  scope :zero_length, -> { where("affiliations.end_date = affiliations.start_date") }
  scope :with_duration, -> {
    where("affiliations.end_date IS NULL OR affiliations.start_date IS NULL
           OR affiliations.end_date <> affiliations.start_date")
  }

  # Affiliations whose #status_on(date) equals the given status, expressed in SQL
  # so it composes as a subquery (e.g. person-id narrowing). Kept in lock-step with
  # #status_on by an executable agreement spec.
  scope :with_status, ->(status, on: Date.current) {
    case status
    when "Active"
      where(inactive: false)
        .where("affiliations.start_date IS NULL OR affiliations.start_date <= ?", on)
        .where("affiliations.end_date IS NULL OR affiliations.end_date >= ?", on)
    when "Upcoming"
      where(inactive: false).where("affiliations.start_date > ?", on)
    when ACTIVE_OR_UPCOMING
      # Either of the above: not flagged inactive and not ended. A row that ended
      # before `on` is Inactive whatever its start date, so this needs no start
      # clause — it matches exactly the rows #status_on calls Active or Upcoming.
      where(inactive: false).where("affiliations.end_date IS NULL OR affiliations.end_date >= ?", on)
    when "Inactive"
      where("affiliations.inactive = ? OR affiliations.end_date < ?", true, on)
    else
      none
    end
  }

  before_validation :normalize_title
  before_validation :skip_if_duplicate
  # Runs before validation so a reassigned org drops its stale organization_address_id
  # before organization_address_belongs_to_organization would reject it.
  before_validation :reset_org_scoped_links_on_org_change, on: :update
  before_validation :default_to_sole_address, on: :create
  before_save :set_inactive_from_dates
  after_save :sync_organization_status_with_affiliations
  after_save :sync_organization_affiliation_dates
  after_destroy :sync_organization_status_with_affiliations
  after_destroy :sync_organization_affiliation_dates

  # Methods
  def facilitator?
    type == TYPE_FACILITATOR
  end

  def job?
    type == TYPE_JOB
  end

  def display_title
    facilitator? ? FACILITATOR_LABEL : title
  end

  # Starts and ends on the same day — the shape a training leaves when nobody
  # completed it: a no-show, a cancellation, a transfer out, or a partial attendance
  # (only an attended training confers facilitation, ADR-0001 D8a). No organization-level
  # reading of the program counts it. In-memory twin of the .zero_length scope.
  def zero_length?
    end_date.present? && end_date == start_date
  end

  # Genuinely active now — the in-memory twin of the `active` scope and of
  # status_on == "Active", so already-loaded affiliations can be filtered in Ruby
  # without another query (e.g. on list pages that preload affiliations). A
  # future-start row is Upcoming, not Active.
  def active?
    status_on == "Active"
  end

  # Not yet started: a future start date, not flagged inactive and not ended.
  # The in-memory twin of status_on == "Upcoming".
  def upcoming?
    status_on == "Upcoming"
  end

  # Ended or flagged, as of a date — the in-memory twin of status_on == "Inactive".
  # Prefer this to the raw `inactive` column when judging a row for display: the
  # column is only re-derived on save (set_inactive_from_dates), so a term that
  # simply lapsed still reads `inactive: false` until something touches it.
  def inactive_on?(date = Date.current)
    status_on(date) == "Inactive"
  end

  # This affiliation's status as of a date: Inactive (flagged or ended), Upcoming
  # (future start), otherwise Active. The in-memory twin of the .with_status scope.
  def status_on(date = Date.current)
    return "Inactive" if inactive? || (end_date && end_date < date)
    return "Upcoming" if start_date && start_date > date
    "Active"
  end

  def name
    "#{person.name}" if person
  end

  # Only edited dates are checked, so legacy out-of-range dates don't block unrelated saves.
  def implausible_edited_dates
    %i[start_date end_date].select do |attr|
      date = self[attr]
      date && will_save_change_to_attribute?(attr) && !DATE_RANGE.cover?(date)
    end
  end

  private

  # The linked address must be one of this affiliation's organization's own
  # addresses — not a stray address or another org's / person's address.
  def organization_address_belongs_to_organization
    return if organization_address.blank?

    valid = organization_address.addressable_type == "Organization" &&
            organization_address.addressable_id == organization_id
    errors.add(:organization_address_id, "must be an address of this organization") unless valid
  end

  def normalize_title
    self.title = title&.strip.presence
    self.title = nil if facilitator?
  end

  def edited_dates_have_plausible_years
    implausible_edited_dates.each do |attr|
      errors.add(attr, "must have a year between #{DATE_RANGE.min.year} and #{DATE_RANGE.max.year}")
    end
  end

  def job_title_is_not_facilitator_label
    return unless job?
    return unless title == FACILITATOR_LABEL

    errors.add(:title, "can't be #{FACILITATOR_LABEL} — use the Facilitator role type")
  end

  def skip_if_duplicate
    return if implausible_edited_dates.any?

    scope = Affiliation.where(
      organization_id: organization_id,
      person_id: person_id,
      start_date: start_date,
      end_date: end_date,
      inactive: inactive,
      title: title&.strip,
      type: type
    )
    scope = scope.where.not(id: id) if persisted?

    throw(:abort) if scope.exists?
  end

  # When an admin moves the affiliation to a different org (only possible from the
  # standalone edit form), the links scoped to the old org no longer apply:
  #  - event_registration_id is cleared (a row with no link counts as manually
  #    created, which reconciliation leaves alone). The registration's own org
  #    link is separate and is updated in its org-linking step.
  #  - organization_address_id is re-pointed at the new org: an old-org address
  #    would fail organization_address_belongs_to_organization. If the new org has
  #    exactly one active address we adopt it; otherwise it's left blank for an
  #    admin to set after saving.
  def reset_org_scoped_links_on_org_change
    return unless organization_id_changed?

    self.event_registration_id = nil
    self.organization_address_id = sole_address_id
  end

  def default_to_sole_address
    self.organization_address_id ||= sole_address_id
  end

  def sole_address_id
    ids = Address.active.where(addressable_type: "Organization", addressable_id: organization_id).limit(2).pluck(:id)
    ids.first if ids.one?
  end

  # An explicit assignment wins: the date rule alone still reads a row ending today
  # or later as active.
  def set_inactive_from_dates
    return if inactive_changed? || inactive_supplied
    return unless end_date_changed? || start_date_changed?

    self.inactive = end_date.present? && end_date < Date.current
  end

  def sync_organization_affiliation_dates
    org = organization
    affiliations = org.affiliations.where.not(id: destroyed_by_association ? id : nil)

    earliest_start = affiliations.minimum(:start_date)
    has_active = affiliations.active.exists?

    updates = {}
    updates[:start_date] = earliest_start if org.start_date != earliest_start
    if has_active
      updates[:end_date] = nil if org.end_date.present?
    else
      latest_end = affiliations.maximum(:end_date)
      updates[:end_date] = latest_end if org.end_date != latest_end
    end

    org.update_columns(updates) if updates.any?
  end

  # Org status tracks active *Facilitator* affiliations specifically (mirroring the
  # form's status indicator) — a non-facilitator affiliation does not keep an org active.
  # An upcoming-only program is left alone in both directions: a facilitator dated
  # to a future training must not stamp the org Inactive (nothing re-runs this when
  # the start date arrives), but it hasn't started, so it must not stamp it Active
  # either — either way the stored value would read as drift on the edit form.
  def sync_organization_status_with_affiliations
    facilitators = organization.affiliations.facilitators
    if facilitators.active.exists?
      reactivate_organization_if_inactive
    elsif facilitators.with_status("Upcoming").none?
      deactivate_organization_if_no_active_people
    end
  end

  def deactivate_organization_if_no_active_people
    inactive_status = OrganizationStatus.find_by(name: "Inactive")
    return unless inactive_status
    return if organization.organization_status_id == inactive_status.id

    organization.update_column(:organization_status_id, inactive_status.id)

    Ahoy::Tracker.new(user: Current.user).track(
      "autochange.organization",
      resource_type: "Organization",
      resource_id: organization.id,
      resource_title: organization.name,
      change: "status_set_to_inactive",
      reason: "no_active_affiliations"
    )
    note_organization_status("Set to Inactive: no active facilitator affiliations left#{inactive_trigger}.")
  end

  # Only flip back from "Inactive" — the status the deactivation callback sets.
  # Leave Pending/Reinstate/Unknown (and Active) untouched.
  def reactivate_organization_if_inactive
    inactive_status = OrganizationStatus.find_by(name: "Inactive")
    active_status = OrganizationStatus.find_by(name: "Active")
    return unless inactive_status && active_status
    return unless organization.organization_status_id == inactive_status.id

    organization.update_column(:organization_status_id, active_status.id)

    Ahoy::Tracker.new(user: Current.user).track(
      "autochange.organization",
      resource_type: "Organization",
      resource_id: organization.id,
      resource_title: organization.name,
      change: "status_set_to_active",
      reason: "regained_active_affiliation"
    )
    note_organization_status("Set to Active: #{person.full_name} has an active facilitator affiliation.")
  end

  def inactive_trigger
    return "" unless facilitator?

    " after #{person.full_name}'s #{destroyed? ? "was removed" : "ended"}"
  end

  def note_organization_status(body)
    organization.comments.create_as_system!(topic: ORGANIZATION_STATUS_COMMENT_TOPIC, body: body)
  end
end
