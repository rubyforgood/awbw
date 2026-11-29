class User < ApplicationRecord
  include Communicable
  # Include default devise modules. Others available are:
  # :confirmable, :timeoutable and :omniauthable
  devise :database_authenticatable, :recoverable, :confirmable,
    :rememberable, :trackable, :validatable, :lockable

  attr_accessor :locked_will_change

  before_save :sync_locked_at_from_locked

  after_update :track_welcome_instructions
  after_update :track_welcome_completion, if: :welcome_token_cleared?
  after_update :track_login_event
  after_update :track_email_change
  after_update :track_lock_change
  after_update :track_admin_change
  after_update :track_inactive_change
  after_update :track_password_reset_sent
  after_update :track_password_changed

  after_commit :create_email_changed_notification, on: :update
  after_commit :sync_email_to_person, on: [ :create, :update ],
    if: -> { saved_change_to_email? || saved_change_to_person_id? }

  before_destroy :track_account_deleted

  # Associations
  belongs_to :person, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true
  belongs_to :welcome_instructions_sent_by, class_name: "User", optional: true
  belongs_to :favorite_event, class_name: "Event", optional: true
  has_many :bookmarks, dependent: :destroy
  has_many :staff_aliases, dependent: :destroy
  has_many :comments, -> { newest_first }, as: :commentable, dependent: :destroy
  has_many :roles, dependent: :destroy

  # A user account's communications are addressed to its login email.
  def communications_email
    email
  end
  has_many :event_registrations, through: :person

  has_many :reports, foreign_key: :created_by_id, inverse_of: :created_by
  has_many :resources, foreign_key: :created_by_id, inverse_of: :created_by
  has_many :user_forms, dependent: :destroy
  has_many :workshops, foreign_key: :created_by_id, inverse_of: :created_by
  has_many :workshop_logs, foreign_key: :created_by_id, inverse_of: :created_by

  # created_by associations
  has_many :stories_as_creator, foreign_key: :created_by_id, class_name: "Story"
  has_many :story_ideas_as_creator, foreign_key: :created_by_id, class_name: "StoryIdea"
  has_many :workshop_ideas_as_creator, foreign_key: :created_by_id, class_name: "WorkshopIdea"
  has_many :workshop_variations_as_creator, foreign_key: :created_by_id, class_name: "WorkshopVariation"
  has_many :workshop_variation_ideas_creator, foreign_key: :created_by_id, class_name: "WorkshopVariationIdea"

  # has_many through
  has_many :bookmarked_workshops, through: :bookmarks, source: :bookmarkable, source_type: "Workshop"
  has_many :bookmarked_resources, through: :bookmarks, source: :bookmarkable, source_type: "Resource"
  has_many :bookmarked_events, through: :bookmarks, source: :bookmarkable, source_type: "Event"
  has_many :bookmarked_video_recordings, through: :bookmarks, source: :bookmarkable, source_type: "VideoRecording"

  has_many :events, through: :event_registrations
  has_many :organizations, through: :person
  has_many :windows_types, through: :organizations

  has_many :user_form_form_fields, through: :user_forms, dependent: :destroy
  # Nested attributes
  accepts_nested_attributes_for :user_forms
  accepts_nested_attributes_for :comments, allow_destroy: true, reject_if: proc { |attrs| attrs["body"].blank? }


  before_validation :strip_whitespace

  # Validations
  validates :email, presence: true, uniqueness: { case_sensitive: false }
  validate :time_zone_must_be_valid, if: :time_zone_changed?
  validate :person_id_must_be_present_if_previously_set, on: :update
  validates_associated :person, if: -> { person.present? }


  include RemoteSearchable

  # Search Cop
  include SearchCop
  search_scope :search do
    attributes [ :email, :first_name, :last_name, :phone ]
    attributes person_email: "person.email"
    attributes person_email_2: "person.email_2"
    attributes user: "organizations.name"
  end

  SORTS = %w[email person confirmed access admin].freeze
  CONFIRMATION_FILTER_OPTIONS = [
    [ "Not invited", "not_invited" ],
    [ "Invited", "invited" ],
    [ "Not confirmed", "false" ],
    [ "Confirmed", "true" ]
  ].freeze
  HAS_ACCESS_SQL = "users.locked_at IS NULL AND COALESCE(users.inactive, FALSE) = FALSE AND users.confirmed_at IS NOT NULL".freeze

  scope :has_access, -> { where(locked_at: nil, inactive: [ false, nil ]).where.not(confirmed_at: nil) }
  scope :invited, -> { where.not(welcome_instructions_sent_at: nil) }
  scope :unconfirmed, -> { where(confirmed_at: nil) }

  def self.search_by_params(params)
    results = is_a?(ActiveRecord::Relation) ? self : all
    results = results.search(params[:search]) if params[:search].present?
    results = results.where(super_user: params[:super_user] == "true") if params[:super_user].present?
    if params[:access] == "true"
      results = results.has_access
    elsif params[:access] == "false"
      results = results.where("users.inactive = ? OR users.locked_at IS NOT NULL OR users.confirmed_at IS NULL", true)
    end
    results = results.invited if params[:invited] == "true"
    case params[:confirmed]
    when "true" then results = results.where.not(confirmed_at: nil)
    when "false" then results = results.unconfirmed
    when "invited" then results = results.unconfirmed.invited
    when "not_invited" then results = results.unconfirmed.where(welcome_instructions_sent_at: nil)
    end
    results = results.where("users.sign_in_count > 0") if params[:authenticated] == "true"
    results
  end

  # Email tiebreaks every column sort, so boolean columns page deterministically.
  # Direction resolves to a symbol here and is never interpolated into raw SQL.
  def self.sorted_by(sort, direction)
    direction = direction == "asc" ? :asc : :desc
    sorted = case sort
    when "email" then reorder(email: direction)
    when "person" then left_joins(:person).reorder("people.first_name" => direction, "people.last_name" => direction)
    when "confirmed" then reorder(confirmed_at: direction, welcome_instructions_sent_at: direction)
    when "access" then reorder(Arel.sql(HAS_ACCESS_SQL).public_send(direction))
    when "admin" then reorder(super_user: direction)
    else return reorder(:first_name, :last_name)
    end
    sorted.order(:email)
  end

  remote_searchable_by :email

  def self.remote_search(query)
    return none if query.blank?

    pattern = "%#{query}%"
    has_access
      .left_joins(:person)
      .where(
        "users.email LIKE :pattern OR people.first_name LIKE :pattern OR people.last_name LIKE :pattern",
        pattern: pattern
      )
  end

  def remote_search_label
    { id: id, label: full_name_with_email }
  end

  # Not limited to has_access (unlike remote_search) — the activity log spans deactivated and historical accounts.
  def self.activity_search(query)
    return none if query.blank?

    pattern = "%#{sanitize_sql_like(query.to_s.strip)}%"
    left_joins(:person).where(
      "users.email LIKE :p OR users.first_name LIKE :p OR users.last_name LIKE :p OR " \
      "people.first_name LIKE :p OR people.last_name LIKE :p OR people.legal_first_name LIKE :p OR " \
      "people.email LIKE :p OR people.email_2 LIKE :p OR " \
      "CONCAT(people.first_name, ' ', people.last_name) LIKE :p OR " \
      "CONCAT(people.legal_first_name, ' ', people.last_name) LIKE :p OR " \
      "CONCAT(users.first_name, ' ', users.last_name) LIKE :p",
      p: pattern
    )
  end

  def active_for_authentication?
    super && !inactive?
  end

  # Instance-level mirror of the `has_access` scope: the account can sign in —
  # confirmed, not locked, not deactivated.
  def has_access?
    locked_at.nil? && !inactive? && confirmed_at.present?
  end

  def has_role?(role, on: nil)
    role = role.to_s
    return false if on.nil? && Role::RESOURCE_ROLES.include?(role)
    return false if on && Role::GLOBAL_ROLES.include?(role)
    return false if on && !on.persisted?

    scope = roles.where(role: role)
    scope = on ? scope.where(roleable: on) : scope.global
    scope.exists?
  end

  def paid_member?
    return @paid_member if defined?(@paid_member)

    @paid_member = person&.paid_member? || false
  end

  def bookmark_for(record)
    if bookmarks.loaded?
      bookmarks.detect { |b| b.bookmarkable_type == record.class.name && b.bookmarkable_id == record.id && !b.destroyed? }
    else
      bookmarks.find_by(bookmarkable: record)
    end
  end

  def full_name
    if person
      person.full_name
    else
      if !first_name || first_name.empty?
        email
      else
        "#{first_name} #{last_name}"
      end
    end
  end

  def full_name_with_email
    person ? "#{person.full_name} (#{email})" : email
  end

  def first_name_or_email
    person&.first_name.presence || email
  end

  def submitted_monthly_report(submitted_date = Date.today, windows_type, organization_id)
    Report.where(organization_id: organization_id, type: "MonthlyReport", date: submitted_date,
      windows_type: windows_type).last
  end

  def organization_monthly_workshop_logs(date, *windows_type)
    where = windows_type.map { |wt| "windows_type_id = ?" }

    logs = organizations.map do |organization|
      organization.workshop_logs.where(where.join(" OR "), *windows_type)
    end.flatten
    logs = logs.select do |log|
      log.workshop_held_on && log.workshop_held_on.month == date.month.to_i &&
        log.workshop_held_on.year == date.year.to_i
    end.flatten
    logs.uniq.group_by { |log| log.workshop_held_on }
  end

  def deletable?
    !reports.exists? &&
      !workshop_logs.exists? &&
      !resources.exists? &&
      !workshops.exists? &&
      !stories_as_creator.exists? &&
      !story_ideas_as_creator.exists? &&
      !workshop_ideas_as_creator.exists? &&
      !workshop_variations_as_creator.exists? &&
      !workshop_variation_ideas_creator.exists?
  end

  def name
    person ? person.name : email
  end

  def primary_asset # method needed for idea_submitted_fyi mailer
  end

  def gallery_assets # method needed for idea_submitted_fyi mailer
    []
  end

  # Override Devise to always send confirmation to the pending email when present.
  # Devise's default checks `pending_reconfirmation?` but can still route to the
  # current email in some flows. This ensures the confirmation always targets the
  # unconfirmed (new) email address.
  #
  # The invite sender (the staff member who triggered it, when one did) rides
  # through the mailer opts as a plain id — DeviseMailer reads it to attribute the
  # notification it logs, since it has no request and no current_user. Passing an
  # id rather than stashing it on the record keeps it intact if the confirmation
  # is ever delivered async (the record round-trips through GlobalID; the opts don't).
  def send_confirmation_instructions(sender: nil, bulk: false)
    generate_confirmation_token! unless @raw_confirmation_token
    target = unconfirmed_email.presence || email
    opts = { to: target }
    opts[:sender_id] = sender.id if sender
    opts[:bulk] = true if bulk
    send_devise_notification(:confirmation_instructions, @raw_confirmation_token, opts)
  end

  def invited?
    welcome_instructions_sent_at.present?
  end

  def set_welcome_instructions_token!
    loop do
      self.welcome_instructions_token = Devise.friendly_token
      break unless self.class.exists?(welcome_instructions_token: welcome_instructions_token)
    end

    self.welcome_instructions_created_at = Time.current
    save!
  end

  def clear_welcome_instructions_token!
    update_columns(
      welcome_instructions_token: nil,
      welcome_instructions_created_at: nil
    )
  end


  def track_auth_event(name, properties = {})
    payload = { name: name, properties: properties.merge(
      record_id: id, record_type: "User", updated_by_id: updated_by_id,
      resource_type: "User", resource_id: id, resource_title: "#{self.name} (#{email})"
    ) }
    Analytics::LifecycleBuffer.push(payload)
  end

  def locked
    locked_at.present?
  end

  def locked=(value)
    @locked_will_change = true
    @locked_value = ActiveModel::Type::Boolean.new.cast(value)
  end

  private

  def strip_whitespace
    self.first_name = first_name&.strip
    self.last_name = last_name&.strip
    self.email = email&.strip
  end

  def time_zone_must_be_valid
    return if ActiveSupport::TimeZone[time_zone]

    errors.add(:time_zone, "is not a valid time zone")
  end

  def person_id_must_be_present_if_previously_set
    return unless person_id_was.present?
    return if person_id.present?

    errors.add(:person_id, "cannot be removed once set")
  end


  def after_confirmation
    super
    track_auth_event("auth.email_confirmed", { changes: { email: { after: email } } })
  end

  def after_lock
    super
    track_auth_event("auth.account_locked")
  end

  def after_unlock
    super
    track_auth_event("auth.account_unlocked", { unlocked_at: Time.current })
  end

  def track_welcome_instructions
    return unless saved_change_to_welcome_instructions_sent_at?
    track_auth_event("auth.welcome_instructions_sent")
  end

  def track_account_deleted
    track_auth_event("auth.account_deleted")
  end

  def track_email_change
    if saved_change_to_email?
      from, to = saved_change_to_email
      track_auth_event("auth.email_changed", { changes: { email: { before: from, after: to } } })
    elsif saved_change_to_unconfirmed_email? && unconfirmed_email.present?
      track_auth_event("auth.email_update_requested", { changes: { email: { before: email, after: unconfirmed_email } } })
    end
  end

  def track_lock_change
    return unless saved_change_to_locked_at?

    if locked_at.present?
      track_auth_event("auth.account_locked", { locked_at: locked_at })
    else
      track_auth_event("auth.account_unlocked", { unlocked_at: Time.current })
    end
  end

  def track_admin_change
    return unless saved_change_to_super_user?

    from, to = saved_change_to_super_user
    if super_user?
      track_auth_event("auth.admin_granted", { changes: { admin: { before: "revoked", after: "granted" } } })
    else
      track_auth_event("auth.admin_revoked", { changes: { admin: { before: "granted", after: "revoked" } } })
    end
  end

  def track_login_event
    return unless saved_change_to_sign_in_count?

    track_auth_event("auth.login", {
      sign_in_count: sign_in_count
    })
  end

  def welcome_token_cleared?
    saved_change_to_welcome_instructions_token? &&
      welcome_instructions_token.nil?
  end

  def track_welcome_completion
    track_auth_event("auth.account_setup_completed")
  end

  def track_inactive_change
    return unless saved_change_to_inactive?

    if inactive?
      track_auth_event("auth.account_deactivated")
    else
      track_auth_event("auth.account_reactivated")
    end
  end

  def track_password_reset_sent
    return unless saved_change_to_reset_password_sent_at? && reset_password_sent_at.present?
    track_auth_event("auth.password_reset_sent", { sent_at: reset_password_sent_at })
  end

  def track_password_changed
    return unless saved_change_to_encrypted_password?
    track_auth_event("auth.password_changed")
  end

  # A login whose email changed while staying on the same person replaces its old address;
  # a newly linked login keeps the person's own email (see PersonLoginEmailSync).
  def sync_email_to_person
    previous_login_email = saved_change_to_email&.first unless saved_change_to_person_id?
    PersonLoginEmailSync.call(self, previous_login_email:)
  end

  # Emails a security notice to the new login address and to the one it replaced,
  # so an unexpected change is noticed at the old inbox too. Reconfirmable means
  # the email only changes once the new address is confirmed (or an admin
  # confirms it), so this never fires on an unconfirmed request.
  def create_email_changed_notification
    return unless previous_changes.key?("email")

    from, to = previous_changes["email"]
    [ to, from ].compact_blank.uniq(&:downcase).each do |recipient_email|
      NotificationServices::CreateNotification.call(
        noticeable: self,
        person: person,
        recipient_role: :person,
        recipient_email: recipient_email,
        kind: :account_email_changed,
        notification_type: 1
      )
    end
  end

  def sync_locked_at_from_locked
    return unless @locked_will_change

    if @locked_value
      self.locked_at = Time.current unless locked_at.present?
    else
      self.locked_at = nil
      self.failed_attempts = 0
    end
  end
end
