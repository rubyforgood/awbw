class ProfileChangeRequest < ApplicationRecord
  include OutsideUsaTypeable

  belongs_to :person
  belongs_to :requested_by, class_name: "User"
  belongs_to :reviewed_by, class_name: "User", optional: true
  # The specific records a request targets, snapshotted at submission so a later
  # change to the person's affiliations can't move the target out from under it.
  belongs_to :organization, optional: true
  belongs_to :affiliation, optional: true
  belongs_to :professional_license, optional: true
  belongs_to :proposed_organization_address, class_name: "Address", optional: true

  typed_outside_usa :proposed_state

  OTHER_FIELD = "other".freeze
  LICENSE_FIELD = "professional_license".freeze
  # A name change someone saved on their own profile, logged already resolved.
  NAME_FIELD = "name".freeze
  EMAIL_FIELDS = %w[primary_email secondary_email].freeze
  REQUESTABLE_FIELDS = [ *EMAIL_FIELDS, "organization_name", "affiliation", LICENSE_FIELD, OTHER_FIELD ].freeze
  FIELDS = [ *REQUESTABLE_FIELDS, NAME_FIELD ].freeze
  FIELD_LABELS = {
    "primary_email" => "Primary email",
    "secondary_email" => "Secondary email",
    "organization_name" => "Organization name",
    "affiliation" => "Affiliation details",
    LICENSE_FIELD => "Professional license",
    OTHER_FIELD => "Profile data",
    NAME_FIELD => "Name"
  }.freeze
  # Fields whose new value is concrete enough for "Apply now" to write directly.
  AUTO_APPLIABLE_FIELDS = [ *EMAIL_FIELDS, "organization_name" ].freeze
  STATUSES = %w[pending resolved declined].freeze
  ALL_STATUSES = "all".freeze
  RESOLUTION_METHODS = %w[approved manual].freeze
  # What an affiliation request is asking to change (stored in requested_value),
  # so the person picks a structured category rather than only free text.
  AFFILIATION_CHANGE_TITLE = "Title or role".freeze
  AFFILIATION_CHANGE_DATES = "Start or end dates".freeze
  AFFILIATION_CHANGE_ORGANIZATION = "Organization".freeze
  AFFILIATION_CHANGE_REMOVE = "Remove this affiliation".freeze
  AFFILIATION_CHANGE_ADD = "Add a new affiliation".freeze
  AFFILIATION_CHANGE_WORK_ADDRESS = "Work address".freeze
  AFFILIATION_CHANGE_UPDATE_WORK_ADDRESS = "Change work address".freeze
  AFFILIATION_CHANGE_OTHER = "Other".freeze
  AFFILIATION_CHANGE_TYPES = [
    AFFILIATION_CHANGE_TITLE,
    AFFILIATION_CHANGE_DATES,
    AFFILIATION_CHANGE_ORGANIZATION,
    AFFILIATION_CHANGE_REMOVE,
    AFFILIATION_CHANGE_ADD,
    AFFILIATION_CHANGE_WORK_ADDRESS,
    AFFILIATION_CHANGE_UPDATE_WORK_ADDRESS,
    AFFILIATION_CHANGE_OTHER
  ].freeze
  AFFILIATION_WORK_ADDRESS_CATEGORIES = [ AFFILIATION_CHANGE_WORK_ADDRESS, AFFILIATION_CHANGE_UPDATE_WORK_ADDRESS ].freeze
  # Approve applies these directly; "Other" is free text an admin handles by hand.
  AFFILIATION_AUTO_CATEGORIES = (AFFILIATION_CHANGE_TYPES - [ AFFILIATION_CHANGE_OTHER ]).freeze
  PROPOSED_ADDRESS_FIELDS = %i[proposed_street_address proposed_city proposed_state proposed_zip_code].freeze

  validates :field, inclusion: { in: FIELDS }
  validates :status, inclusion: { in: STATUSES }
  validates :resolution_method, inclusion: { in: RESOLUTION_METHODS }, allow_nil: true
  validates :requested_value, presence: true, unless: -> { other? || license? || name? }
  validates :requested_value, format: { with: URI::MailTo::EMAIL_REGEXP, message: "must be a valid email address" },
                              if: -> { field.in?(EMAIL_FIELDS) && requested_value.present? }
  validates :proposed_email_type, inclusion: { in: Person::CONTACT_TYPES }, allow_blank: true
  validates :details, presence: true, if: :requires_details?
  validate :email_request_changes_something, if: -> { pending? && email? }
  validate :affiliation_belongs_to_person
  validate :professional_license_belongs_to_person
  validates :professional_license, presence: true, if: :license?
  validate :affiliation_target_present, if: -> { field == "affiliation" }
  validate :affiliation_proposed_values, if: -> { field == "affiliation" }
  validate :one_pending_per_target, if: :pending?
  validate :left_organizations_are_current, if: -> { pending? && ends_other_organizations? }

  before_validation :snapshot_target, on: :create
  before_validation :clear_irrelevant_affiliation_fields, if: -> { field == "affiliation" }

  scope :pending, -> { where(status: "pending") }
  scope :resolved, -> { where(status: "resolved") }
  scope :declined, -> { where(status: "declined") }
  scope :newest_first, -> { order(created_at: :desc) }
  # Who sent it: the person themselves, or staff filing it for them (from the profile).
  SUBMITTERS = { "person" => "Self", "staff" => "Staff" }.freeze
  scope :self_submitted, -> { joins(:requested_by).where("users.person_id = profile_change_requests.person_id") }
  scope :staff_filed, -> { joins(:requested_by).where("users.person_id IS NULL OR users.person_id <> profile_change_requests.person_id") }
  scope :submitted_by, ->(submitter) { submitter == "staff" ? staff_filed : self_submitted }
  scope :about_organization, ->(organization) {
    left_joins(:affiliation).where(organization: organization)
      .or(left_joins(:affiliation).where(affiliations: { organization_id: organization.id }))
  }
  TYPES = { "name" => "Name", "email" => "Email", "address" => "Address", "affiliation" => "Affiliation",
            "license" => "License", "other" => "Other" }.freeze
  scope :of_type, ->(type) {
    case type
    when "name" then where(field: NAME_FIELD)
    when "email" then where(field: EMAIL_FIELDS)
    when "address" then where(field: "affiliation", requested_value: AFFILIATION_WORK_ADDRESS_CATEGORIES)
    when "affiliation" then where(field: %w[organization_name affiliation]).where.not(field: "affiliation", requested_value: AFFILIATION_WORK_ADDRESS_CATEGORIES)
    when "license" then where(field: LICENSE_FIELD)
    when "other" then where(field: OTHER_FIELD)
    else all
    end
  }
  # Email requests, free-text "Profile data" ones, and logged name changes.
  # Prose matches from the start of a word, so "Art" doesn't find "start".
  scope :asking_for_name_or_email, ->(term) {
    where(field: [ *EMAIL_FIELDS, OTHER_FIELD ])
      .where("profile_change_requests.requested_value LIKE :like OR REGEXP_LIKE(profile_change_requests.details, :word_start, 'i')",
             like: "%#{sanitize_sql_like(term)}%", word_start: "\\b#{Regexp.escape(term)}")
      .or(logging_name(term))
  }
  # Matches the old and new names in LogNameChange's "First name: Jane → (blank)" lines, not the label or "(blank)".
  scope :logging_name, ->(term) {
    where(field: NAME_FIELD)
      .where("REGEXP_LIKE(profile_change_requests.details, ?, 'i')", ": .*\\b(?!blank\\))#{Regexp.escape(term)}")
  }

  def staff_filed? = requested_by.person_id != person_id

  def pending? = status == "pending"
  def resolved? = status == "resolved"
  def declined? = status == "declined"
  def other? = field == OTHER_FIELD
  def name? = field == NAME_FIELD
  def license? = field == LICENSE_FIELD
  def email? = field.in?(EMAIL_FIELDS)

  def auto_appliable?
    return true if field.in?(AUTO_APPLIABLE_FIELDS)
    return proposed_work_address_given? if work_address_change?

    field == "affiliation" && requested_value.in?(AFFILIATION_AUTO_CATEGORIES) && !new_organization?
  end

  # Removing a Facilitator row closes the person's AWBW program at that organization.
  def closing_program?
    field == "affiliation" && requested_value == AFFILIATION_CHANGE_REMOVE && affiliation&.facilitator?
  end

  def ends_other_organizations?
    field == "affiliation" && requested_value == AFFILIATION_CHANGE_ADD && left_organization_ids.present?
  end

  # Where the person works now — the jobs a new one could replace.
  def current_organizations
    Organization.where(id: person.affiliations.active_or_pending.select(:organization_id)).where.not(id: organization_id).order(:name)
  end

  # What approving a "this replaced a job I left" add request would end.
  def affiliations_ending_elsewhere
    return Affiliation.none unless ends_other_organizations?

    person.affiliations.active_or_pending.where(organization_id: left_organization_ids).where.not(organization_id: organization_id).includes(:organization)
  end

  # Approving offers to carry their facilitator role over; on by default when it ends one elsewhere.
  def confer_facilitator_by_default?
    affiliations_ending_elsewhere.facilitators.exists?
  end

  def work_address_change?
    field == "affiliation" && requested_value.in?(AFFILIATION_WORK_ADDRESS_CATEGORIES)
  end

  # A request from before work addresses were structured carries only free text in details.
  def proposed_work_address_given?
    proposed_organization_address_id.present? || proposed_city.present?
  end

  def typed_work_address_label
    return if proposed_city.blank?

    [ proposed_street_address, proposed_city, [ proposed_state, proposed_zip_code ].compact_blank.join(" ") ].compact_blank.join(", ")
  end

  # An add request for an organization that isn't in the portal yet — staff create it by hand.
  def new_organization?
    requested_value == AFFILIATION_CHANGE_ADD && organization_id.blank? && proposed_organization_name.present?
  end

  def field_label
    FIELD_LABELS.fetch(field, field.humanize)
  end

  # A human-readable summary of the proposed change, for the admin card and emails.
  def proposed_change_summary
    return unless field == "affiliation"

    case requested_value
    when AFFILIATION_CHANGE_TITLE then proposed_title
    when AFFILIATION_CHANGE_DATES then proposed_dates_label
    when AFFILIATION_CHANGE_ORGANIZATION then proposed_organization_name
    when AFFILIATION_CHANGE_REMOVE then closing_program? ? close_program_summary : "End-date and mark inactive"
    when *AFFILIATION_WORK_ADDRESS_CATEGORIES then proposed_organization_address&.name || typed_work_address_label
    when AFFILIATION_CHANGE_ADD then [ proposed_title, organization&.name || new_organization_label, proposed_dates_label ].compact_blank.join(" · ")
    end
  end

  def close_program_summary
    last_day = proposed_end_date&.strftime("%b %-d, %Y") || "the day it's approved"
    "Close the program as of #{last_day}#{" and end their job there" if leaving_job?}"
  end

  def new_organization_label
    "#{proposed_organization_name} (not in the portal yet)" if new_organization?
  end

  def proposed_dates_label
    start_text = proposed_start_date&.strftime("%b %-d, %Y")
    end_text = proposed_end_date&.strftime("%b %-d, %Y")
    return "#{start_text} – #{end_text}" if start_text && end_text
    return "Starts #{start_text}" if start_text
    "Ends #{end_text}" if end_text
  end

  # The organization an "organization name" request renames. Snapshotted on
  # create; falls back to the person's primary organization for older rows.
  def target_organization
    organization || person.primary_organization
  end

  # The value the request would change, read live from the person.
  def current_value
    case field
    when "primary_email" then person.user&.email
    when "secondary_email" then person.email_2
    when "organization_name" then target_organization&.name
    when LICENSE_FIELD then professional_license&.decorate&.summary
    end
  end

  def current_email_type
    case field
    when "primary_email" then person.email_type.presence || person.user&.email_type
    when "secondary_email" then person.email_2_type
    end
  end

  # Starts an email request from what's on file, so asking to change only the type
  # doesn't mean retyping the address.
  def prefill_current_email
    return unless email?

    self.requested_value ||= current_value
    self.proposed_email_type ||= current_email_type
  end

  # A one-line description of the affiliation an affiliation request targets.
  def affiliation_summary
    return unless affiliation

    org = affiliation.organization&.name
    [ affiliation.decorate.display_title, org ].compact.join(" @ ")
  end

  def resolve!(method:, reviewer:, note: nil)
    update!(status: "resolved", resolution_method: method, reviewed_by: reviewer,
            reviewed_at: Time.current, reviewer_note: note.presence)
  end

  def decline!(reviewer:, note: nil)
    update!(status: "declined", resolution_method: nil, reviewed_by: reviewer,
            reviewed_at: Time.current, reviewer_note: note.presence)
  end

  private

  def snapshot_target
    self.organization ||= person&.primary_organization if field == "organization_name"
  end

  def requires_details?
    other? || license? || name? || (closing_program? && pending?) || (field == "affiliation" && requested_value == AFFILIATION_CHANGE_OTHER)
  end

  # A category's hidden sibling inputs still post their (stale) values; drop the
  # ones this category doesn't use so the stored request stays clean.
  def clear_irrelevant_affiliation_fields
    self.affiliation_id = nil if requested_value == AFFILIATION_CHANGE_ADD
    self.organization_id = nil unless requested_value == AFFILIATION_CHANGE_ADD
    self.proposed_title = nil unless requested_value.in?([ AFFILIATION_CHANGE_TITLE, AFFILIATION_CHANGE_ADD ])
    self.proposed_start_date = nil unless requested_value.in?([ AFFILIATION_CHANGE_DATES, AFFILIATION_CHANGE_ADD ])
    self.proposed_end_date = nil unless requested_value.in?([ AFFILIATION_CHANGE_DATES, AFFILIATION_CHANGE_ADD, AFFILIATION_CHANGE_REMOVE ])
    self.leaving_job = false unless closing_program?
    self.left_organization_ids = (Array(left_organization_ids).compact_blank.map(&:to_i).uniq.presence if requested_value == AFFILIATION_CHANGE_ADD)
    self.proposed_organization_name = nil unless requested_value.in?([ AFFILIATION_CHANGE_ORGANIZATION, AFFILIATION_CHANGE_ADD ])
    self.proposed_organization_name = nil if requested_value == AFFILIATION_CHANGE_ADD && organization_id.present?
    self.proposed_organization_address_id = nil unless work_address_change?
    PROPOSED_ADDRESS_FIELDS.each { |attribute| self[attribute] = nil } if !work_address_change? || proposed_organization_address_id.present?
  end

  def left_organizations_are_current
    return if (left_organization_ids - current_organizations.ids).empty?

    errors.add(:left_organization_ids, "must be organizations you currently work with")
  end

  def affiliation_belongs_to_person
    return if affiliation.blank?
    errors.add(:affiliation, "is not one of this person's affiliations") if affiliation.person_id != person_id
  end

  def email_request_changes_something
    return if requested_value.blank?
    return unless requested_value.casecmp?(current_value.to_s)
    return if proposed_email_type.present? && proposed_email_type != current_email_type

    errors.add(:base, "That's already what's on file. Change the address or its type.")
  end

  def professional_license_belongs_to_person
    return if professional_license.blank?
    errors.add(:professional_license, "is not one of this person's licenses") if professional_license.person_id != person_id
  end

  # Every affiliation category except "add a new" / "other" acts on an existing row.
  def affiliation_target_present
    return if requested_value.in?([ AFFILIATION_CHANGE_ADD, AFFILIATION_CHANGE_OTHER ])
    errors.add(:affiliation_id, "must be selected") if affiliation_id.blank?
  end

  def affiliation_proposed_values
    case requested_value
    when AFFILIATION_CHANGE_TITLE
      errors.add(:proposed_title, "can't be blank") if proposed_title.blank?
    when AFFILIATION_CHANGE_DATES
      errors.add(:base, "Enter a new start or end date") if proposed_start_date.blank? && proposed_end_date.blank?
    when AFFILIATION_CHANGE_ORGANIZATION
      errors.add(:proposed_organization_name, "can't be blank") if proposed_organization_name.blank?
    when AFFILIATION_CHANGE_ADD
      errors.add(:base, "Pick an organization, or type its name if it's not on the list") if organization_id.blank? && proposed_organization_name.blank?
      errors.add(:proposed_title, "can't be blank") if proposed_title.blank?
    when *AFFILIATION_WORK_ADDRESS_CATEGORIES
      work_address_proposed_values if pending?
    end
  end

  def work_address_proposed_values
    if proposed_organization_address
      errors.add(:proposed_organization_address, "isn't one of this organization's addresses") if proposed_organization_address.addressable != affiliation&.organization
    elsif [ proposed_street_address, proposed_city, proposed_state ].any?(&:blank?)
      errors.add(:base, affiliation&.organization&.addresses&.any? ? "Pick an address from the list, or enter its street, city, and state" : "Enter the street, city, and state of your work address")
    end
  end

  # One open request per target — per (person, field) for email/organization, and
  # per affiliation or license for those requests, so a person can flag two
  # different affiliations at once but not stack duplicates on the same one.
  def one_pending_per_target
    scope = ProfileChangeRequest.pending
                                .where(person_id: person_id, field: field, affiliation_id: affiliation_id,
                                       professional_license_id: professional_license_id)
                                .where.not(id: id)
    errors.add(:base, "You already have a pending request for this.") if scope.exists?
  end
end
