class Notification < ApplicationRecord
  belongs_to :person, optional: true
  belongs_to :sender, class_name: "User", optional: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true
  belongs_to :noticeable, polymorphic: true, optional: true
  belongs_to :parent_notification, class_name: "Notification", optional: true
  belongs_to :root_notification, class_name: "Notification", optional: true
  # A bulk reminder's optional button to one ticket callout (or one resource on
  # it). Kept on the row so a resend rebuilds the same email.
  belongs_to :linked_callout, class_name: "RegistrationTicketCallout", optional: true
  belongs_to :linked_resource, class_name: "Resource", optional: true
  has_many :child_notifications, class_name: "Notification", foreign_key: :parent_notification_id, dependent: :nullify

  # enum notification_type: { created_record: 0, updated_record: 1 } # TODO - convert integer enum data to symbols

  KINDS = %w[
    contact_us
    contact_us_fyi

    welcome_instructions
    sign_in_instructions
    account_confirmation
    account_confirmation_fyi
    account_email_change_requested
    account_email_changed
    account_confirmed
    account_confirmed_fyi
    account_unlock_fyi
    reset_password
    reset_password_fyi

    event_registration_confirmation
    event_registration_confirmation_fyi
    event_registration_duplicate
    event_registration_duplicate_fyi
    event_registration_cancelled
    event_registration_cancelled_fyi
    event_registration_reminder
    bulk_payment_confirmation
    bulk_payment_confirmation_fyi
    idea_submitted
    idea_submitted_fyi
    story_promoted
    story_promoted_fyi
    story_shared_with_funder
    workshop_promoted
    workshop_promoted_fyi
    workshop_variation_promoted
    workshop_variation_promoted_fyi
    workshop_log_submitted
    workshop_log_submitted_fyi

    form_submission_confirmation
    form_submission_confirmation_fyi
    form_link_request

    profile_change_requested
    profile_change_requested_fyi
    profile_change_reviewed

    membership_invoice

    manual_log
  ].freeze

  # Channels for a manually logged communication. "autoemail" is the default
  # (an email sent through the system); "email" records a message sent by hand,
  # and phone/text/video are logged after the fact.
  CHANNELS = %w[autoemail email phone text video].freeze

  # Channels an admin can pick when logging a communication by hand. "autoemail"
  # is excluded — it is reserved for email this platform sends automatically.
  MANUAL_CHANNELS = (CHANNELS - %w[autoemail]).freeze

  # Attributes an admin may set when logging or editing a manual communication
  # inline (nested under a parent record's form). `created_at` is editable so a
  # contact can be logged after the fact with the date/time it actually happened.
  # Shared by every host controller so they permit the same set.
  PERMITTED_LOG_ATTRIBUTES = %i[
    id channel sender_id email_subject email_body_text direction responded
    created_at noticeable_type noticeable_id _destroy
  ].freeze

  # Devise-originated kinds that require security tokens and cannot be resent
  # through the notification system. Admins should use Devise's own resend
  # mechanisms for these.
  DEVISE_KINDS = %w[
    account_confirmation
    reset_password
    welcome_instructions
    sign_in_instructions
  ].freeze

  NOTICEABLE_TYPES = %w[
    ContinuingEducationRegistration
    EventRegistration
    FormSubmission
    Grant
    GrantPeriod
    Membership
    Payment
    Person
    ProfileChangeRequest
    Scholarship
    Story
    StoryIdea
    TopicSubscription
    User
    Workshop
    WorkshopIdea
    WorkshopLog
    WorkshopMonthlyReport
    WorkshopVariation
    WorkshopVariationIdea
  ].freeze

  EMAIL_TOPICS = [
    [ "Admin FYI (all)", "[FYI]" ],
    [ "Admin FYI: event registration confirmed", "[FYI] New event registration" ],
    [ "Admin FYI: event scholarship registration confirmed", "[FYI] New event scholarship registration" ],
    [ "Admin FYI: duplicate event registration", "[FYI] DUPLICATE event" ],
    [ "Admin FYI: event registration cancelled", "[FYI] Event registration cancelled" ],
    [ "Admin FYI: event scholarship registration cancelled", "[FYI] Event scholarship registration cancelled" ],
    [ "Admin FYI: bulk payment", "[FYI] New bulk payment" ],
    [ "Admin FYI: idea submitted", "submission by" ],
    [ "Admin FYI: story promoted", "Story idea promoted" ],
    [ "Admin FYI: workshop idea published", "Workshop idea published" ],
    [ "Admin FYI: password reset", "[FYI] New password reset" ],
    [ "Admin FYI: workshop log submission", "New WorkshopLog submission" ],
    [ "Admin FYI: form submission", "[FYI] New form submission" ],
    [ "Admin FYI: contact form submission", "contact form submission" ],
    [ "Form: submission confirmation", "We received your response" ],
    [ "Form: link to complete", "Link to complete" ],
    [ "Contact: form confirmation", "We received your message" ],
    [ "Event registration cancelled", "Event registration cancelled" ],
    [ "Event scholarship registration cancelled", "Event scholarship registration cancelled" ],
    [ "Event registration received", "Event registration received" ],
    [ "Event scholarship registration received", "Event scholarship registration received" ],
    [ "Duplicate event registration received", "AWBW Portal: DUPLICATE event" ],
    [ "Bulk payment: confirmation", "Bulk payment received" ],
    [ "Idea: confirmation (all)", "has been received" ],
    [ "Story: promotion confirmation", "is now a story" ],
    [ "Workshop idea: published confirmation", "Your workshop idea has been published" ],
    [ "Idea: confirmation: workshop log", "workshop log has been received" ],
    [ "Membership: bulk invoice", "Your membership invoice" ],
    [ "User: confirm new email", "Confirm your new email address" ],
    [ "User: password reset", "Password reset request" ],
    [ "User: unlock instructions", "Unlock instructions" ],
    [ "User: welcome instructions", "Welcome instructions" ],
    [ "User: account active", "Your AWBW Portal account is active" ],
    [ "User: sign-in code", "Your AWBW Portal sign-in code" ]
  ].freeze

  RECIPIENT_ROLES = %w[
    admin
    person
  ].freeze

  # Direction of a communication relative to the person it is about. "outgoing"
  # (the default) was sent to the person by staff or the portal; "incoming" was
  # sent by the person themselves and is being logged after the fact.
  DIRECTIONS = %w[outgoing incoming].freeze

  # Synthetic activity name matching an ahoy event's "verb.noun" shape, so a
  # communication filters and displays like an event on the admin timeline.
  COMMUNICATION_TIMELINE_PREFIX = "communication".freeze
  TIMELINE_NAMES_BY_DIRECTION = {
    "outgoing" => "communication.sent",
    "incoming" => "communication.received"
  }.freeze

  # Scopes
  scope :delivered, -> { where.not(delivered_at: nil) }
  scope :undelivered, -> { where(delivered_at: nil) }
  # A manual follow-up flag any staff member can raise on any communication —
  # the same idea as Comment#flagged, and independent of the responded/
  # requires_response reply-tracking axis.
  scope :flagged, -> { where(flagged: true) }
  # Portal-sent emails: everything the platform emails a person (channel
  # "autoemail") — automated transactional messages and admin bulk sends alike.
  # Excludes hand-logged staff communications (manual channels). This is the set
  # a non-admin (the person) may see about themselves.
  scope :portal_sent, -> { where(channel: "autoemail") }

  # The portal launched on this date. Any undelivered email created before it is
  # pre-launch data (imported/legacy) whose delivery job is long gone — it will
  # never send, so we retire it from the "pending" treatment (see #archived?)
  # rather than flagging tens of thousands of old rows as stuck.
  LAUNCHED_ON = Date.new(2026, 1, 1)

  # Plain-language explanation of the Archived status for the status tooltip.
  ARCHIVED_HELP = "Undelivered messages imported from the Dashboard on Jan 1, 2026".freeze

  # SQL counterparts of the derived status predicates (#failed?/#archived? and
  # the pending fallback) so the list can filter by a status that isn't stored.
  # Pending stays inclusive of resent-but-still-undelivered rows on purpose.
  scope :failed, -> { where.not(error_at: nil).where(delivered_at: nil) }
  scope :archived, -> { where(delivered_at: nil, error_at: nil).where(created_at: ...LAUNCHED_ON) }
  scope :pending, -> { where(delivered_at: nil, error_at: nil).where(created_at: LAUNCHED_ON..) }
  # Every row in a resend chain: a resend itself, or an original that has been
  # resent — the same rows that carry the "Resent"/"Resend #N" indicator.
  scope :resent, -> {
    resent_root_ids = Notification.where.not(root_notification_id: nil).select(:root_notification_id)
    where.not(parent_notification_id: nil).or(where(id: resent_root_ids))
  }

  STATUS_FILTER_OPTIONS = [
    [ "Delivered", "delivered" ],
    [ "Pending", "pending" ],
    [ "Failed", "failed" ],
    [ "Resent", "resent" ],
    [ "Archived", "archived" ]
  ].freeze

  validates :kind, presence: true, inclusion: { in: KINDS }
  validates :recipient_role, presence: true, inclusion: { in: RECIPIENT_ROLES }
  validates :recipient_email, presence: true
  validates :notification_type, presence: true
  validates :channel, inclusion: { in: CHANNELS }, allow_nil: true
  validates :direction, presence: true, inclusion: { in: DIRECTIONS }
  # A hand-logged communication must carry a subject (it's the line shown to the
  # user); the nested flow drops blank-subject rows via reject_if, so this only
  # bites the standalone "New communication" form.
  validates :email_subject, presence: true, if: :manual_log?

  # A manually logged communication (created inline, e.g. from the registration
  # edit page) records a contact that already happened — fill in the sensible
  # defaults so it validates without going through the delivery pipeline.
  before_validation :apply_manual_log_defaults, on: :create, if: -> { kind.blank? }
  # The portal only ever sends autoemails; every other channel is a hand-logged
  # communication, so a non-autoemail channel with no kind yet defaults to
  # "manual_log". We only fill in a *blank* kind — an already-set kind is never
  # silently overwritten, so a real notification keeps its kind even if some
  # caller sets a manual channel on it.
  before_validation :classify_manual_channel_as_manual_log, if: -> { kind.blank? && channel.present? && channel != "autoemail" }
  # "autoemail" is reserved for messages the portal sends automatically — it can
  # be neither selected in the manual form nor set on a hand-logged (manual_log)
  # communication. Fall back to a manual channel so one is never autoemail (the
  # channel column defaults to "autoemail", so this also covers a blank choice).
  before_validation :force_manual_log_channel, if: :manual_log?
  # A contact_us_fyi is always something a person sent us — stamp it incoming.
  before_validation :mark_incoming, on: :create, if: -> { kind == "contact_us_fyi" }
  # Bind the communication to the person who received it, resolved from the
  # address at creation so it survives that person later changing their email.
  # Callers that already know the person set it directly; this only fills a blank.
  before_validation :assign_person_from_recipient_email, on: :create, if: -> { person_id.blank? && recipient_email.present? }
  # A notification's audit stamps follow its sender (the staff member the
  # communication is from), not whoever's request created the row — a bulk send
  # runs in a background job with no Current.user, and a system send has no sender
  # at all. Set both at create, overriding the Current.user-based UserStampable
  # default (this callback runs after it); later edits still stamp the editor.
  before_validation :match_stamps_to_sender, on: :create

  def manual_log?
    kind == "manual_log"
  end

  def incoming?
    direction == "incoming"
  end

  def timeline_activity_name
    TIMELINE_NAMES_BY_DIRECTION.fetch(direction)
  end

  # Scopes
  scope :email, ->(email) { where("notifications.recipient_email LIKE ?", "%#{email}%") }
  scope :participant_name, ->(name) { joins(:people)
      .joins("INNER JOIN users ON users.email = notifications.recipient_email")
      .where("people.name LIKE ?", "%#{name}%") }
  scope :record_type, ->(record_type) { where(noticeable_type: record_type.to_s.camelize.titleize.gsub(" ", "")) }
  scope :subject_line, ->(subject) { where("notifications.email_subject LIKE ?", "%#{subject}%") }
  scope :email_topic, ->(topic) { where("notifications.email_subject LIKE ?", "%#{topic}%") }
  # Subject/body keyword match — mirrors Comment.matching so one keyword box can
  # filter the combined comments + communications feed.
  scope :matching, ->(term) {
    pattern = "%#{sanitize_sql_like(term.to_s.strip.downcase)}%"
    where("LOWER(notifications.email_subject) LIKE :pattern OR LOWER(notifications.email_body_text) LIKE :pattern", pattern: pattern)
  }
  scope :created_on_or_after, ->(value) {
    date = parse_date(value)
    date ? where("notifications.created_at >= ?", date.beginning_of_day) : all
  }
  scope :created_on_or_before, ->(value) {
    date = parse_date(value)
    date ? where("notifications.created_at <= ?", date.end_of_day) : all
  }
  # The staff user on the sending side, plus the person's own incoming messages
  # when that user is the contact — the counterpart of a comment's author, so one
  # picker can search both in the combined feed.
  scope :from_user, ->(user_id) {
    user = User.find_by(id: user_id)
    next none unless user

    where(sender_id: user.id).or(where(direction: "incoming", recipient_email: user.email))
  }

  # contact_us_fyi is included explicitly for historical rows predating #mark_incoming.
  scope :requires_response, -> { where(direction: "incoming").or(where(kind: "contact_us_fyi")) }
  scope :no_response_needed, -> { where.not(direction: "incoming").where.not(kind: "contact_us_fyi") }
  scope :responded_status, ->(status) {
    case status.to_s
    when "yes" then requires_response.where(responded: true)
    when "no"  then requires_response.where(responded: false)
    when "na"  then no_response_needed
    else all
    end
  }

  # Delivery axis mirroring the per-row status in the index, plus the resend
  # cross-axis. Each case maps to the matching scope above; "resent" overlaps the
  # others (a row keeps its own delivery status and may also be in a resend chain).
  scope :delivery_status, ->(status) {
    case status.to_s
    when "delivered" then delivered
    when "pending" then pending
    when "failed" then failed
    when "resent" then resent
    when "archived" then archived
    else all
    end
  }

  # Shared follow-up axis with Comment#follow_up_status: "needed" is an open item
  # on either side ("responded" and "none" only a communication can be).
  scope :follow_up_status, ->(status) {
    case status.to_s
    when "needed" then requires_response.where(responded: false)
    when "responded" then requires_response.where(responded: true)
    when "none" then no_response_needed
    else all
    end
  }

  def self.parse_date(value)
    Date.iso8601(value.to_s)
  rescue ArgumentError
    nil
  end

  def self.email_topic_phrase(label)
    EMAIL_TOPICS.assoc(label)&.last
  end

  def self.search_by_params(params)
    stories = is_a?(ActiveRecord::Relation) ? self : all
    stories = stories.email(params[:email]) if params[:email].present?
    stories = stories.participant_name(params[:participant_name]) if params[:participant_name].present?
    stories = stories.subject_line(params[:subject_line]) if params[:subject_line].present?
    topic_phrase = email_topic_phrase(params[:email_topic]) if params[:email_topic].present?
    stories = stories.email_topic(topic_phrase) if topic_phrase.present?
    stories = stories.record_type(params[:record_type]) if params[:record_type].present?
    stories = stories.responded_status(params[:responded_status]) if params[:responded_status].present?
    stories = stories.delivery_status(params[:delivery_status]) if params[:delivery_status].present?
    stories = stories.matching(params[:query]) if params[:query].present?
    stories = stories.created_on_or_after(params[:from]) if params[:from].present?
    stories = stories.created_on_or_before(params[:to]) if params[:to].present?
    # Shared names with Comment.search_by_params, so the combined person feed can
    # hand both models the same filter params.
    stories = stories.subject_line(params[:subject]) if params[:subject].present?
    stories = stories.from_user(params[:author_id]) if params[:author_id].present?
    stories = stories.where(noticeable_type: params[:source]) if params[:source].present?
    stories = stories.follow_up_status(params[:follow_up]) if params[:follow_up].present?
    stories = stories.flagged if params[:flagged] == "1"
    stories
  end

  def resendable?
    !kind.in?(DEVISE_KINDS)
  end

  def requires_response?
    incoming? || kind == "contact_us_fyi"
  end

  def delivered?
    delivered_at.present?
  end

  def failed?
    error_at.present? && !delivered?
  end

  # A pre-launch undelivered email — legacy data that never sent. Shown as
  # "Archived" (neutral) instead of "Pending" so the old backlog doesn't read
  # as a live problem. Delivered/failed rows keep their own status.
  def archived?
    return false if delivered? || failed?

    created_at.present? && created_at.to_date < LAUNCHED_ON
  end

  # An autoemail normally delivers within seconds of enqueue, so one still
  # undelivered past this window is stuck (its job never completed). Fresh
  # pending emails inside the window aren't flagged, so a normal in-flight send
  # doesn't briefly read as a problem; archived ones are intentionally retired,
  # so they aren't flagged either.
  DELIVERY_GRACE_PERIOD = 1.hour

  def stuck_pending?
    return false if delivered? || failed? || archived?

    created_at.present? && created_at < DELIVERY_GRACE_PERIOD.ago
  end

  def record_error!(exception)
    update!(
      error_message: exception.message.truncate(500),
      error_class: exception.class.name,
      error_at: Time.current
    )
  end

  def resend_count
    # If this notification has a root, use that; otherwise, this IS the root
    root_id = root_notification_id || id

    # Memoize to avoid repeated queries
    @resend_count ||= Notification.where(root_notification_id: root_id)
                                   .where.not(id: root_id)
                                   .count
  end

  def resend?
    parent_notification_id.present?
  end

  def original_notification
    root_notification || self
  end

  # Get the resend number (position in the chain from root)
  # Returns 1 for the first resend, 2 for the second, etc.
  def resend_number
    return nil unless resend?

    # Memoize to avoid repeated queries
    @resend_number ||= begin
      # Get all resent notifications in the chain ordered by creation time
      # (excludes the root notification itself)
      root_id = root_notification_id
      all_resends = Notification.where(root_notification_id: root_id)
                                .order(:created_at)
                                .pluck(:id)

      # Find this notification's position (1-indexed)
      all_resends.index(id) + 1
    end
  end

  private

  def match_stamps_to_sender
    self.created_by_id = sender_id
    self.updated_by_id = sender_id
  end

  def apply_manual_log_defaults
    self.kind = "manual_log"
    self.recipient_role ||= "person"
    self.notification_type ||= 0
    self.delivered_at ||= Time.current
  end

  def force_manual_log_channel
    self.channel = "email" if channel.blank? || channel == "autoemail"
  end

  def classify_manual_channel_as_manual_log
    self.kind = "manual_log"
  end

  def mark_incoming
    self.direction = "incoming"
  end

  def assign_person_from_recipient_email
    self.person = Person.find_by_any_email(recipient_email)
  end
end
