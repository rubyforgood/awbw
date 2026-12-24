class Person < ApplicationRecord
  include RemoteSearchable, TagFilterable, Trendable, WindowsTypeFilterable, SectorsTaggable, AgeGroupTaggable, StaffTaggable
  include Communicable
  include FilemakerCoded
  filemaker_archived_in FmRolodex

  pay_customer default_payment_processor: :stripe

  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true

  # A merge can leave several logins on one person; show the most recently updated (every sign-in bumps it).
  has_one :user, -> { order(updated_at: :desc, id: :desc) }, inverse_of: :person, dependent: :nullify
  has_many :affiliations, dependent: :destroy
  has_many :organizations, through: :affiliations
  has_many :professional_licenses, dependent: :destroy
  has_many :profile_change_requests, dependent: :destroy
  has_many :memberships
  has_many :membership_invoices, through: :memberships
  has_many :invoiced_membership_invoices, as: :invoicee, class_name: "MembershipInvoice",
           dependent: :restrict_with_error
  has_many :attention_membership_invoices, class_name: "MembershipInvoice",
           foreign_key: :attention_person_id, dependent: :nullify
  has_many :windows_types, through: :organizations

  has_many :addresses, as: :addressable, dependent: :destroy
  has_many :bookmarks, as: :bookmarkable, dependent: :destroy
  has_many :comments, -> { newest_first }, as: :commentable, dependent: :destroy
  has_many :contact_methods, as: :contactable, dependent: :destroy
  has_many :active_phones, -> { phone.where(inactive: false) }, as: :contactable, class_name: "ContactMethod"
  # Searching someone up reads their live addresses only: a retired one is still
  # the right place to SHOW them (Address::STANDING) but a wrong place to find them.
  has_many :active_addresses, -> { active }, as: :addressable, class_name: "Address", inverse_of: :addressable
  has_many :categorizable_items, inverse_of: :categorizable, as: :categorizable, dependent: :destroy
  has_many :sectorable_items, as: :sectorable, dependent: :destroy
  has_many :other_responses, as: :owner, dependent: :destroy
  has_many :invoices, as: :invoicee, dependent: :restrict_with_error
  has_many :stories_as_spotlighted_facilitator, inverse_of: :spotlighted_facilitator, class_name: "Story",
           dependent: :restrict_with_error
  has_many :stories_as_author, inverse_of: :author, class_name: "Story", foreign_key: :author_id,
           dependent: :restrict_with_error
  has_many :stories_as_co_author, inverse_of: :co_author, class_name: "Story", foreign_key: :co_author_id,
           dependent: :restrict_with_error
  has_many :workshop_variations_as_author, inverse_of: :author, class_name: "WorkshopVariation",
           foreign_key: :author_id, dependent: :restrict_with_error
  has_many :workshops_as_author, inverse_of: :author, class_name: "Workshop", foreign_key: :author_id,
           dependent: :restrict_with_error
  has_many :community_news_as_author, inverse_of: :author, class_name: "CommunityNews", foreign_key: :author_id,
           dependent: :restrict_with_error
  has_many :resources_as_author, inverse_of: :author, class_name: "Resource", foreign_key: :author_id,
           dependent: :restrict_with_error
  has_many :video_recordings_as_author, inverse_of: :author, class_name: "VideoRecording", foreign_key: :author_id,
           dependent: :restrict_with_error
  has_many :story_ideas_as_author, inverse_of: :author, class_name: "StoryIdea", foreign_key: :author_id,
           dependent: :restrict_with_error
  has_many :story_ideas_as_co_author, inverse_of: :co_author, class_name: "StoryIdea", foreign_key: :co_author_id,
           dependent: :restrict_with_error
  has_many :story_ideas_as_spotlighted_facilitator, inverse_of: :spotlighted_facilitator, class_name: "StoryIdea",
           foreign_key: :spotlighted_facilitator_id, dependent: :restrict_with_error
  has_many :workshop_ideas_as_author, inverse_of: :author, class_name: "WorkshopIdea", foreign_key: :author_id,
           dependent: :restrict_with_error
  has_many :workshop_variation_ideas_as_author, inverse_of: :author, class_name: "WorkshopVariationIdea",
           foreign_key: :author_id, dependent: :restrict_with_error
  has_many :workshop_logs_as_author, inverse_of: :author, class_name: "WorkshopLog", foreign_key: :author_id,
           dependent: :restrict_with_error
  has_many :workshop_monthly_reports_as_author, inverse_of: :author, class_name: "WorkshopMonthlyReport", foreign_key: :author_id,
           dependent: :restrict_with_error
  # has_many through
  has_many :event_registrations, foreign_key: :registrant_id, dependent: :destroy
  has_many :topic_subscriptions, dependent: :destroy
  has_many :event_staffs, dependent: :destroy
  has_many :scholarships, foreign_key: :recipient_id, dependent: :destroy
  has_many :grants, as: :funder, dependent: :destroy
  has_many :events, through: :event_registrations
  has_many :staffed_events, through: :event_staffs, source: :event
  has_many :categories, through: :categorizable_items
  has_many :sectors, through: :sectorable_items
  has_many :form_submissions, dependent: :destroy
  has_many :form_completions, dependent: :destroy

  # Asset associations
  has_one_attached :avatar, dependent: :purge do |attachable|
    attachable.variant :thumbnail,
      resize_to_limit: [ 256, 256 ],
      format: :webp,
      saver: { quality: 80 }
  end

  # Set by the people form, which reports a matching other first name instead of dropping it.
  attr_accessor :reject_matching_legal_first_name

  before_validation :normalize_names
  before_destroy :destroy_memberships, prepend: true
  before_destroy :prevent_locked_destroy, prepend: true

  # Unicode-aware, plus the zero-width characters [[:space:]] skips; pasted addresses carry both.
  EMAIL_WHITESPACE = /[[:space:]\u200B-\u200D\u2060\uFEFF]/
  normalizes :email, :email_2, with: ->(email) { email.gsub(EMAIL_WHITESPACE, "").presence }

  # Validations
  validates :avatar,
            content_type: %w[image/png image/jpeg image/webp],
            size: { less_than: 5.megabytes },
            unless: -> { Rails.env.test? }
  validates :first_name, presence: true, length: { maximum: 255 }
  validates :last_name, presence: true, length: { maximum: 255 }
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP, message: "must be a valid email address" }, allow_blank: true, length: { maximum: 255 }
  validates :email_2, format: { with: URI::MailTo::EMAIL_REGEXP, message: "must be a valid email address" }, allow_blank: true, length: { maximum: 255 }
  validates :legal_first_name, length: { maximum: 255 }
  validates :middle_name, length: { maximum: 255 }
  validate :legal_first_name_differs_from_first_name, if: :reject_matching_legal_first_name
  validates :pronouns, length: { maximum: 255 }
  validates :pronunciation, length: { maximum: 255 }
  validates :best_time_to_call, length: { maximum: 255 }
  validates :racial_ethnic_identity, length: { maximum: 255 }
  validates :linked_in_url, length: { maximum: 255 }
  validates :facebook_url, length: { maximum: 255 }
  validates :instagram_url, length: { maximum: 255 }
  validates :youtube_url, length: { maximum: 255 }
  validates :twitter_url, length: { maximum: 255 }
  validate :unique_name_and_email_combination
  validate :locked_name_is_fixed, on: :update
  validates :deceased_on, absence: { message: "needs Deceased checked" }, unless: :deceased?
  validates :deceased_on, comparison: { less_than_or_equal_to: -> { Date.current }, message: "can't be in the future" }, allow_nil: true

  after_commit :lock_login_accounts, on: [ :create, :update ], if: -> { saved_change_to_deceased?(to: true) }

  # Autocorrect and pasted text swap in look-alike dashes; storing a plain hyphen keeps "Smith-Jones" one person.
  DASH_VARIANTS = /[\u2010-\u2015\u2212]/
  NAME_AND_EMAIL_INDEX = "index_people_on_name_and_email".freeze

  def self.normalize_name(name)
    name&.strip&.gsub(DASH_VARIANTS, "-")
  end

  NAME_PART_SEPARATORS = /[\s-]+/

  def self.name_parts(name)
    normalize_name(name).to_s.downcase.split(NAME_PART_SEPARATORS).compact_blank
  end

  # "Smith-Jones", "Smith Jones", and "Smith" all share a part, so a registrant who drops or respaces half a compound name stays one person.
  def self.last_names_overlap?(one, other)
    parts = name_parts(one)
    other_parts = name_parts(other)
    return false if parts.empty? || other_parts.empty?

    (parts - other_parts).empty? || (other_parts - parts).empty?
  end

  def self.same_name?(one, other)
    one.to_s.squish.casecmp?(other.to_s.squish)
  end

  def legal_first_name_differs?(name)
    !Person.same_name?(name, first_name)
  end

  def other_first_name_blank_or_same?
    legal_first_name.blank? || !legal_first_name_differs?(legal_first_name)
  end

  CONTACT_TYPES = [ "work", "personal" ].freeze
  UNKNOWN_CONTACT_TYPE = "unknown"
  # What an email can be stored as; people choosing their own pick from CONTACT_TYPES.
  EMAIL_TYPES = [ *CONTACT_TYPES, UNKNOWN_CONTACT_TYPE ].freeze
  validates :email_type, inclusion: { in: EMAIL_TYPES }, allow_blank: true
  validates :email_2_type, inclusion: { in: EMAIL_TYPES }, allow_blank: true

  # Unknown is a recorded answer, not a known one, so a flow that asks what kind of
  # email this is still has to ask.
  def known_email_type? = email_type.in?(CONTACT_TYPES)
  def known_email_2_type? = email_2_type.in?(CONTACT_TYPES)

  # Anonymity isn't one of these — it's the separate `anonymous_contributions` flag,
  # since a person still has to be listed somehow on the people index.
  DISPLAY_NAME_PREFERENCES = %w[full_name first_name_last_initial first_name_only last_name_only].freeze
  # The one switch for the name format a new person starts with.
  DEFAULT_DISPLAY_NAME_PREFERENCE = "first_name_last_initial"
  attribute :display_name_preference, :string, default: DEFAULT_DISPLAY_NAME_PREFERENCE

  DISPLAY_NAME_PREFERENCE_LABELS = {
    "full_name" => "First and last name",
    "first_name_last_initial" => "First name and last initial",
    "first_name_only" => "First name only",
    "last_name_only" => "Last name only"
  }.freeze

  validates :display_name_preference, inclusion: { in: DISPLAY_NAME_PREFERENCES }
  # Mirrors SectorsTaggable's single-primary rule for age ranges — the chip
  # editor's single-star JS is the first line of defense, this guards imports,
  # the console, and bad form posts. Person-only: organizations aggregate
  # several members' primary age groups, so they legitimately have more than one.
  validate :at_most_one_primary_age_range
  # TODO: add validation for zip code containing only numbers
  # TODO: add validation on STATE
  # TODO: add validation on phone number type

  # Nested attributes
  accepts_nested_attributes_for :addresses, allow_destroy: true,
                                reject_if: proc { |attrs| Address.unfilled_attributes?(attrs) }
  accepts_nested_attributes_for :contact_methods, allow_destroy: true, reject_if: :all_blank
  accepts_nested_attributes_for :sectorable_items, allow_destroy: true,
                                reject_if: proc { |attrs| attrs["sector_id"].blank? }
  # Age ranges edit through cocoon nested fields like sectors. A scoped view of
  # categorizable_items (AgeRange categories only) so the form's add/remove and
  # primary toggle round-trip as nested attributes — the is_primary flag splits
  # primary vs additional.
  has_many :age_range_categorizable_items,
           -> { joins(category: :category_type).where(category_types: { name: AgeGroupTaggable::AGE_RANGE_CATEGORY_TYPE }) },
           class_name: "CategorizableItem", as: :categorizable, inverse_of: :categorizable
  accepts_nested_attributes_for :age_range_categorizable_items, allow_destroy: true,
                                reject_if: proc { |attrs| attrs["category_id"].blank? }
  # The picker can submit the same age range twice (two new rows), which the
  # CategorizableItem uniqueness validation can't catch — both are unsaved, so
  # both INSERT and hit the DB unique index. Collapse duplicates before validation.
  before_validation :dedupe_age_range_items
  accepts_nested_attributes_for :user, update_only: true
  # Only a new row needs an organization; an owner's work-address pick sends just id + address.
  accepts_nested_attributes_for :affiliations, allow_destroy: true,
    reject_if: proc { |attrs| attrs["id"].blank? && attrs["organization_id"].blank? }
  accepts_nested_attributes_for :comments, allow_destroy: true, reject_if: proc { |attrs| attrs["body"].blank? }
  # A blank row (number + kind + state + expiry all empty) is ignored rather than
  # creating an empty license.
  accepts_nested_attributes_for :professional_licenses, allow_destroy: true,
    reject_if: proc { |attrs| attrs.slice("number", "kind", "issuing_state", "issuing_state_outside_usa", "issuing_country", "expires_on").values.all?(&:blank?) }

  # Search Cop
  include SearchCop
  search_scope :search do
    attributes :first_name, :legal_first_name, :last_name, :email, :email_2

    scope { left_joins(:user, :contact_methods, :addresses) }
    attributes user_first_name: "user.first_name"
    attributes user_last_name:  "user.last_name"
    attributes user_email:      "user.email"
    attributes user_phone:      "user.phone"
    attributes contact_methods_phone: "contact_methods.value"
    attributes address_street: "addresses.street_address"
    attributes address_city:   "addresses.city"
    attributes address_state:  "addresses.state"
    attributes address_zip:    "addresses.zip_code"
    attributes address_phone:  "addresses.phone"

    attributes all: [ :first_name, :legal_first_name, :last_name, :email, :email_2,
                      "user.first_name", "user.last_name", "user.email", "user.phone",
                      "contact_methods.value",
                      "addresses.street_address", "addresses.city", "addresses.state",
                      "addresses.zip_code", "addresses.phone" ]
    options :all, type: :text, default: true, default_operator: :or
  end

  search_scope :search_name_email do
    attributes :first_name, :legal_first_name, :last_name, :email, :email_2
    attributes all: [ :first_name, :legal_first_name, :last_name, :email, :email_2 ]
    options :all, type: :text, default: true, default_operator: :or
  end

  search_scope :search_contact do
    scope { left_joins(:contact_methods, :addresses) }
    attributes phone:   "contact_methods.value"
    attributes street:  "addresses.street_address"
    attributes city:    "addresses.city"
    attributes state:   "addresses.state"
    attributes zip:     "addresses.zip_code"
    attributes county:  "addresses.county"
    attributes country: "addresses.country"
    attributes all: [ "contact_methods.value",
                      "addresses.street_address", "addresses.city", "addresses.state",
                      "addresses.zip_code", "addresses.county", "addresses.country" ]
    options :all, type: :text, default: true, default_operator: :or
  end

  # Alongside `search_contact` above, not in place of it: the people index keeps
  # the box it has. This one answers the attendees page, over live addresses and
  # with the wider prefix set.
  include ContactSearchable
  searches_contact :contact_methods, :active_addresses, as: :search_location

  FIRST_NAME_HIDDEN_PREFERENCES = %w[last_name_only].freeze
  LAST_NAME_HIDDEN_PREFERENCES = %w[first_name_last_initial first_name_only].freeze

  SHARED_CONTACT_MATCH_SQL = <<~SQL.squish
    (people.first_name LIKE :pattern AND people.display_name_preference NOT IN (:first_name_hidden))
    OR (people.last_name LIKE :pattern AND people.display_name_preference NOT IN (:last_name_hidden))
    OR (people.profile_show_email AND (people.email LIKE :pattern OR users.email LIKE :pattern))
  SQL

  # Spaces and periods are dropped on both sides so an initialled name ("Cathy S.") finds itself.
  DISPLAYED_NAME_MATCH_SQL = <<~SQL.squish
    (people.display_name_preference NOT IN (:first_name_hidden)
      AND LOWER(REPLACE(people.first_name, ' ', '')) LIKE :name)
    OR (people.display_name_preference NOT IN (:last_name_hidden)
      AND LOWER(REPLACE(people.last_name, ' ', '')) LIKE :name)
    OR (people.display_name_preference = 'full_name'
      AND LOWER(REPLACE(CONCAT(people.first_name, people.last_name), ' ', '')) LIKE :name)
    OR (people.display_name_preference = 'first_name_last_initial'
      AND LOWER(REPLACE(CONCAT(people.first_name, LEFT(people.last_name, 1)), ' ', '')) LIKE :name)
  SQL

  # Matches only the name parts #name shows, so search can't surface a hidden last name.
  scope :displayed_name_like, ->(query) {
    name = query.to_s.gsub(/[\s.]+/, "").downcase
    if name.blank?
      none
    else
      where(DISPLAYED_NAME_MATCH_SQL, name: "%#{sanitize_sql_like(name)}%",
            first_name_hidden: FIRST_NAME_HIDDEN_PREFERENCES, last_name_hidden: LAST_NAME_HIDDEN_PREFERENCES)
    end
  }

  # Same term syntax as SearchCop: a quoted phrase is one term, otherwise split on whitespace.
  SEARCH_TERM_PATTERN = /"([^"]*)"|'([^']*)'|(\S+)/

  def self.search_terms(query)
    query.to_s.scan(SEARCH_TERM_PATTERN).map { |groups| groups.compact.first }.compact_blank
  end

  ON_FILE_OR_REQUESTED_SQL = <<~SQL.squish
    people.first_name LIKE :pattern OR people.legal_first_name LIKE :pattern OR people.last_name LIKE :pattern
    OR people.email LIKE :pattern OR people.email_2 LIKE :pattern
    OR people.id IN (:requesters)
  SQL

  # The one place change requests join a name search: every term must match the name or email
  # on file, or one from a change request. Callers pass with_requests from ProfileChangeRequestPolicy#search?.
  scope :on_file_or_requested_name_email, ->(query) {
    terms = search_terms(query)
    next none if terms.empty?

    terms.reduce(all) do |relation, term|
      relation.where(ON_FILE_OR_REQUESTED_SQL,
                     pattern: "%#{sanitize_sql_like(term)}%",
                     requesters: ProfileChangeRequest.asking_for_name_or_email(term).select(:person_id))
    end
  }

  def self.matching_name_email(query, with_requests: false)
    return search_name_email(query) unless with_requests

    where(id: unscoped.search_name_email(query).select(:id))
      .or(where(id: unscoped.on_file_or_requested_name_email(query).select(:id)))
  end

  # Contact-info search for non-admins: every term must match something the person's profile shows.
  def self.shared_contact_search(query)
    search_terms(query).reduce(all) do |relation, term|
      matches = unscoped.left_joins(:user).where(
        SHARED_CONTACT_MATCH_SQL,
        pattern: "%#{sanitize_sql_like(term)}%",
        first_name_hidden: FIRST_NAME_HIDDEN_PREFERENCES,
        last_name_hidden: LAST_NAME_HIDDEN_PREFERENCES
      )
      relation.where(id: matches.select(:id))
    end
  end

  scope :organization_ids, ->(organization_ids)  { joins(:affiliations)
                                                     .where(affiliations: { organization_id: organization_ids }) }
  scope :published, -> { searchable.with_active_facilitator_affiliations }
  scope :searchable, -> { where(profile_is_searchable: true, deceased: false) }
  scope :deceased, -> { where(deceased: true) }
  # The public people directory is a directory of *active facilitators*, so only
  # a currently-active Facilitator affiliation makes a person publicly visible —
  # a non-facilitator role (Counselor, Board Member) or a lapsed/upcoming
  # facilitator does not. Non-admins see only these; everyone else is admin-only.
  scope :with_active_facilitator_affiliations, -> {
    joins(:affiliations)
      .merge(Affiliation.facilitators.active)
      .distinct
  }
  scope :where_user_not_locked, -> {
    left_joins(:user).where(users: { locked_at: nil }).or(
      left_joins(:user).where(users: { id: nil })
    )
  }
  scope :organization_name, ->(organization_name) {
    return all if organization_name.blank?
    left_joins(affiliations: :organization)
      .where("organizations.name LIKE ?", "%#{sanitize_sql_like(organization_name)}%")
      .distinct }
  scope :organization_name_or_identifier, ->(query) {
    organization_ids = Organization.matching_identifier(query).pluck(:id)
    next organization_name(query) if organization_ids.empty?

    where(id: Person.organization_name(query).select(:id))
      .or(where(id: Affiliation.where(organization_id: organization_ids).select(:person_id)))
  }
  scope :organization_id, ->(organization_id) {
    joins(:affiliations)
      .where(affiliations: { organization_id: organization_id })
      .distinct }
  scope :sector_leaders, -> {
    joins(:sectorable_items).where(sectorable_items: { is_leader: true }).distinct }
  scope :staff_tagged_with, ->(ids) {
    tag_ids = Array(ids).reject(&:blank?)
    return all if tag_ids.empty?
    joins(:staff_taggings).where(staff_taggings: { staff_tag_id: tag_ids }).distinct }
  scope :authors_of, ->(records) { where(id: records.select(:author_id)) }
  scope :story_authors, -> { authors_of(Story.published).or(where(id: Story.published.select(:co_author_id))) }
  scope :spotlighted_facilitators, -> { where(id: Story.published.select(:spotlighted_facilitator_id)) }
  scope :blog_contributors, -> { where(blog_contributor: true) }
  scope :placeholder_email, -> { where("email REGEXP ?", PlaceholderEmail.sql_pattern) }
  scope :workshop_authors, -> { authors_of(Workshop.published) }
  scope :workshop_variation_authors, -> { authors_of(WorkshopVariation.published) }
  scope :workshop_log_authors, -> { authors_of(WorkshopLog) }
  scope :community_news_authors, -> { authors_of(CommunityNews.published) }
  scope :resource_authors, -> { authors_of(Resource.published) }
  scope :video_authors, -> { authors_of(VideoRecording.published) }
  # An idea naming no author counts for the person behind the account that submitted it.
  scope :idea_submitters, -> {
    [ StoryIdea, WorkshopIdea, WorkshopVariationIdea ].map { |ideas|
      submitting_accounts = User.where(id: ideas.where(author_id: nil).select(:created_by_id))
      authors_of(ideas).or(where(id: submitting_accounts.select(:person_id)))
    }.reduce(:or) }
  # People with at least one currently-active facilitator affiliation.
  scope :facilitators_active, -> {
    where(id: Affiliation.facilitators.active.select(:person_id)) }
  # People with a facilitator affiliation that hasn't started yet (future start,
  # not ended). Independent of the Active filter — someone active at one org and
  # scheduled at another is returned by both.
  scope :facilitators_upcoming, -> {
    where(id: Affiliation.facilitators.with_status("Upcoming").select(:person_id)) }
  # Everyone who is not a currently-active facilitator — the not-active umbrella:
  # people whose facilitator affiliation has ended/is flagged or is upcoming, AND
  # people with no facilitator affiliation at all. Mirrors the org index's
  # "Inactive" (formerly_or_never) filter; Upcoming and Formerly active are
  # narrower options within this set (ADR-0001 D3).
  scope :facilitators_inactive, -> {
    where.not(id: Affiliation.facilitators.active.select(:person_id)) }
  # Not currently active, but a past facilitator term genuinely ended (real end
  # date in the past) — distinguishes "used to facilitate" from merely flagged inactive.
  scope :facilitators_formerly_active, -> {
    ended = Affiliation.facilitators.where.not(end_date: nil)
      .where("affiliations.end_date < ?", Date.current).select(:person_id)
    where(id: ended).where.not(id: Affiliation.facilitators.active.select(:person_id)) }
  # True returnees: a currently-active facilitator term that began after an earlier
  # facilitator term had genuinely ended — "left and came back", not merely serving
  # two orgs at once (both of which the old count-based definition matched;
  # rubyforgood/awbw#2327). The self-join pairs each active term with a prior term of
  # the same person that ended before the active one started.
  scope :boomerang_facilitators, -> {
    returnees = Affiliation.facilitators.active.where.not(start_date: nil)
      .joins("INNER JOIN affiliations prior_terms " \
             "ON prior_terms.person_id = affiliations.person_id " \
             "AND prior_terms.type = '#{Affiliation::TYPE_FACILITATOR}' " \
             "AND prior_terms.end_date IS NOT NULL " \
             "AND prior_terms.end_date < affiliations.start_date")
      .select(:person_id)
    where(id: returnees) }
  # Served a facilitator term there that ended, with none active or upcoming there now.
  scope :facilitators_formerly_active_at, ->(organization_id) {
    terms = Affiliation.facilitators.where(organization_id:)
    where(id: terms.with_duration.where(end_date: ...Date.current).select(:person_id))
      .where.not(id: terms.active_or_pending.select(:person_id)) }
  scope :by_facilitator_status, ->(status) {
    case status
    when "active" then facilitators_active
    when "upcoming" then facilitators_upcoming
    when "inactive" then facilitators_inactive
    when "boomerang" then boomerang_facilitators
    when "formerly_active" then facilitators_formerly_active
    else all
    end }
  scope :subscribed_to_topic, ->(type_ids) {
    ids = Array(type_ids).reject(&:blank?)
    return all if ids.empty?
    joins(:topic_subscriptions)
      .where(topic_subscriptions: { topic_subscription_type_id: ids, unsubscribed_at: nil })
      .distinct }
  scope :with_sector_ids, ->(ids) {
    ids = Array(ids).compact_blank
    return all if ids.empty?
    where(id: SectorableItem.where(sectorable_type: polymorphic_name, sector_id: ids).select(:sectorable_id)) }
  scope :with_age_range_ids, ->(ids) {
    ids = Array(ids).compact_blank
    return all if ids.empty?
    age_range_ids = Category.age_ranges.where(id: ids).select(:id)
    where(id: CategorizableItem.where(categorizable_type: polymorphic_name, category_id: age_range_ids).select(:categorizable_id)) }
  scope :shared_sector_ids, ->(ids) { where(profile_show_sectors: true).with_sector_ids(ids) }
  scope :shared_age_range_ids, ->(ids) { where(profile_show_age_ranges: true).with_age_range_ids(ids) }
  scope :shared_organization_name, ->(name) { where(profile_show_affiliations: true).organization_name(name) }
  scope :shared_organization_id, ->(organization_id) { where(profile_show_affiliations: true).organization_id(organization_id) }
  scope :by_role, ->(role) {
    case role
    when "blog_contributor" then blog_contributors
    when "community_news_author" then community_news_authors
    when "idea_submitter" then idea_submitters
    when "resource_author" then resource_authors
    when "sector_leader" then sector_leaders
    when "spotlighted_facilitator" then spotlighted_facilitators
    when "story_author" then story_authors
    when "video_author" then video_authors
    when "workshop_author" then workshop_authors
    when "workshop_log_author" then workshop_log_authors
    when "workshop_variation_author" then workshop_variation_authors
    else all
    end }

  ROLE_FILTER_OPTIONS = [
    [ "Blog contributors", "blog_contributor" ],
    [ "Community news authors", "community_news_author" ],
    [ "Idea submitters", "idea_submitter" ],
    [ "Resource authors", "resource_author" ],
    [ "Sector leaders", "sector_leader" ],
    [ "Spotlighted facilitators", "spotlighted_facilitator" ],
    [ "Story authors", "story_author" ],
    [ "Video authors", "video_author" ],
    [ "Workshop authors", "workshop_author" ],
    [ "Workshop log authors", "workshop_log_author" ],
    [ "Workshop variation authors", "workshop_variation_author" ]
  ].freeze

  FACILITATOR_STATUS_FILTER_OPTIONS = [
    [ "Active", "active" ],
    [ "Inactive", "inactive" ],
    [ "Upcoming", "upcoming" ],
    [ "Boomerang (left, then active again)", "boomerang" ],
    [ "Formerly active", "formerly_active" ]
  ].freeze

  def self.search_by_params(params)
    results = is_a?(ActiveRecord::Relation) ? self : all
    results = results.shared_contact_search(params[:shared_contact_info]) if params[:shared_contact_info].present?
    results = results.by_role(params[:role]) if params[:role].present?
    results = results.by_facilitator_status(params[:facilitator_status]) if params[:facilitator_status].present?
    results = results.subscribed_to_topic(params[:topic_subscription_type_id]) if params[:topic_subscription_type_id].present?
    results = results.with_sector_ids(params[:sector_ids]) if params[:sector_ids].present?
    results = results.shared_sector_ids(params[:shared_sector_ids]) if params[:shared_sector_ids].present?
    results = results.with_age_range_ids(params[:age_range_ids]) if params[:age_range_ids].present?
    results = results.shared_age_range_ids(params[:shared_age_range_ids]) if params[:shared_age_range_ids].present?
    results = results.category_names_all(params[:category_names_all]) if params[:category_names_all].present?
    results = results.organization_name_or_identifier(params[:organization_name]) if params[:organization_name].present?
    results = results.shared_organization_name(params[:shared_organization_name]) if params[:shared_organization_name].present?
    results = results.organization_id(params[:organization_id]) if params[:organization_id].present?
    results = results.shared_organization_id(params[:shared_organization_id]) if params[:shared_organization_id].present?
    results = results.staff_tagged_with(params[:staff_tag_ids]) if params[:staff_tag_ids].present?
    results = results.windows_type_name(params[:windows_type_name]) if params[:windows_type_name].present?
    results
  end

  # Publicly visible = searchable and a currently-active *facilitator*. The
  # in-memory twin of the `published` scope; computed from the (eager-loaded)
  # affiliations so the people index pays no per-row query. A non-facilitator
  # role or a lapsed/upcoming facilitator is not published (admin-only).
  def published?
    profile_is_searchable? && !deceased? && affiliations.any? { |a| a.facilitator? && a.active? }
  end

  def sector_list
    sectors.pluck(:name)
  end

  # anonymous_contributions boolean => survey consent answer label (true = keep anonymous).
  # Name-format labels live in DISPLAY_NAME_PREFERENCE_LABELS above.
  ANONYMOUS_CONTRIBUTIONS_OPTIONS = {
    false => "Display all my content with my profile name",
    true => "Keep all my content anonymous"
  }.freeze

  # The profile's on/off visibility toggles => the label the edit page shows beside
  # each, in the order it lists them. Each column is also a form smart field (asked
  # Yes/No; see PersonServices::SyncSharingPreferences).
  PROFILE_VISIBILITY_LABELS = {
    "profile_is_searchable" => "Profile is searchable",
    "profile_show_credentials" => "Show credentials",
    "profile_show_pronouns" => "Show pronouns",
    "profile_show_email" => "Show email",
    "profile_show_phone" => "Show phone",
    "profile_show_social_media" => "Show social media",
    "profile_show_bio" => "Show bio",
    "profile_show_member_since" => "Show facilitator since",
    "profile_show_affiliations" => "Show affiliations",
    "profile_show_sectors" => "Show sectors",
    "profile_show_age_ranges" => "Show age ranges",
    "profile_show_events_registered" => "Show registrations",
    "profile_show_resources" => "Show resources",
    "profile_show_stories" => "Show stories",
    "profile_show_workshop_variations" => "Show workshop variations",
    "profile_show_workshops" => "Show workshops"
  }.freeze

  # A profile visibility toggle's stored boolean => the answer a form asks it with.
  PROFILE_VISIBILITY_OPTIONS = { true => "Yes", false => "No" }.freeze

  # Drives the people index and the profile header. Author credits pass an explicit
  # preference (the record's own, which outranks the profile) through `name_for`.
  def name
    name_for(display_name_preference)
  end

  # Formats the name by a given preference rather than the profile's, so a record
  # that stored its own credit preference can win over the profile.
  def name_for(preference)
    case preference
    when "full_name"
      full_name
    when "first_name_last_initial"
      initial = last_name&.first
      initial.present? ? "#{first_name} #{initial}." : first_name.to_s
    when "first_name_only"
      first_name
    when "last_name_only"
      last_name
    end
  end

  # Anonymity is a separate axis from the name format: it suppresses author credits
  # without affecting how they're listed on the people index.
  def effective_author_credit_preference
    return "anonymous" if anonymous_contributions?
    display_name_preference
  end

  def full_name
    "#{first_name} #{last_name}"
  end

  def full_name_noting_deceased
    deceased? ? "#{full_name} (deceased)" : full_name
  end

  # pay gem falls back to person.name without this. `name` returns display preference which we do not want
  def pay_customer_name = full_name

  # Membership billing is Stripe-only. Prefer the reconciled default customer;
  # only create/select a Stripe processor when the person has none.
  def stripe_customer
    pay_customers.active.find_by(processor: "stripe", default: true)
  end

  def stripe_payment_processor
    stripe_customer || begin
      set_payment_processor(:stripe)
      stripe_customer
    end
  end

  # Distinct professional-license types (e.g. "LMFT, LCSW"), shown as a credential
  # suffix after the person's name on their profile (replaces the old free-text
  # credentials field). Nil when no licensed types are on file.
  def license_credentials
    professional_licenses.filter_map { |license| license.kind.presence&.strip }.uniq.join(", ").presence
  end

  # The credentials suffix anywhere this person is named, respecting their opt-out.
  def visible_credentials
    license_credentials if profile_show_credentials?
  end

  # How this person reads wherever they're credited: the profile's name format plus
  # any credentials they show, e.g. "Mae Beale, LMFT, MSW".
  def name_with_credentials
    return nil if name.blank?
    [ name, visible_credentials ].compact_blank.join(", ")
  end

  # Workshop monthly reports are deprecated. Only surface the profile section and its
  # visibility toggle for people who already authored some — newer users never see it.
  def any_workshop_monthly_reports?
    WorkshopMonthlyReport.credited_to_person(self).exists?
  end

  def full_name_with_email
    email = preferred_email
    name = full_name
    if email.present? && name != email
      "#{name} (#{email})"
    else
      name
    end
  end

  def organization_ids
    organizations.pluck(:id)
  end

  # The primary active phone, or the first one on file. Reads the loaded
  # contact_methods when a caller has preloaded it (rosters, CSV exports), so a
  # page or export of people doesn't pay a query per row.
  def phone_number
    phones =
      if contact_methods.loaded?
        contact_methods.to_a.select { |method| method.phone? && !method.inactive? }
      else
        contact_methods.where(kind: :phone, inactive: false).to_a
      end

    (phones.find(&:primary?) || phones.first)&.value
  end

  def primary_organization
    affiliations
      .active
      .order(updated_at: :desc)
      .first&.organization
  end

  # The organization a person facilitates for — the org on their (active, most
  # recent) facilitator affiliation. This is the "program" a scholarship serves.
  # Falls back to any facilitator affiliation when none is currently active.
  # Selects in memory so a preloaded affiliations association (the scholarship
  # index eager-loads it) is reused rather than re-queried per recipient.
  def program_organization
    facilitator_affiliations = affiliations.select(&:facilitator?)
    active = facilitator_affiliations.select(&:active?).max_by(&:updated_at)
    (active || facilitator_affiliations.max_by(&:updated_at))&.organization
  end

  def paid_member?
    memberships
      .where(locked_at: nil, start_date: ..Date.current, end_date: Date.current..)
      .where.not(
        id: MembershipInvoice
              .not_paid_in_full
              .where(start_date: ..Date.current)
              .select(:membership_id)
      )
      .exists?
  end

  def current_membership
    candidates = memberships.reject(&:locked?)
    candidates.find(&:active?) ||
      candidates.select(&:upcoming?).min_by(&:upcoming_start_date) ||
      candidates.max_by { |membership| membership.end_date || Date.new(0) }
  end

  # Facilitator-training events ("TACs") this person registered for and
  # completed (attended). Drives the training column on the scholarship index.
  # Filters in memory to reuse a preloaded event_registrations → event chain.
  def completed_facilitator_trainings
    event_registrations
      .select { |r| r.status == "attended" && r.event&.facilitator_training? }
      .filter_map(&:event)
      .uniq
  end

  # Registrations surfaced as quick-links on the people index: any registration
  # whose event runs from a month ago onward (recently held or upcoming), plus
  # the person's most recent facilitator-training registration as a fallback when
  # no training already falls in that window. Filtered in memory to reuse a
  # preloaded event_registrations → event chain; newest event first.
  def index_quick_registrations
    with_event = event_registrations.select { |r| r.event.present? }
    recent_or_upcoming = with_event.select { |r| r.event.start_date.present? && r.event.start_date >= 1.month.ago.to_date }
    latest_training = with_event.select { |r| r.event.facilitator_training? }.max_by(&:created_at) unless
      recent_or_upcoming.any? { |r| r.event.facilitator_training? }
    ([ latest_training ] + recent_or_upcoming)
      .compact
      .uniq
      .sort_by { |r| r.event.start_date || Date.new(0) }
      .reverse
  end

  def placeholder_email?
    PlaceholderEmail.match?(email)
  end

  def participant_credit?
    persisted? && id == Setting.participant_credit_person_id
  end

  def external_payer?
    persisted? && id == Setting.external_payer_person_id
  end

  # Why a person chosen in App settings can't be renamed, deleted, or merged; nil for everyone else.
  def lock_reason
    return unless persisted? && Setting.locked_person_ids.include?(id)

    external_payer? ? "unmatched payments fall back to it" : "it's chosen in App settings"
  end

  # The lowest numbered placeholder nobody with this name is using yet.
  def next_free_placeholder_email
    scope = Person.where("LOWER(first_name) = ? AND LOWER(last_name) = ?", first_name.downcase, last_name.downcase)
    scope = scope.where.not(id: id) if persisted?
    taken = scope.pluck(:email).filter_map { |address| PlaceholderEmail.number_in(address) }

    PlaceholderEmail.at((1..).find { |number| taken.exclude?(number) })
  end

  # The placeholder records "no address on file", so it never stands in for a real one.
  def email_on_file
    email.presence unless placeholder_email?
  end

  def preferred_email
    user&.email.presence || email_on_file || email_2.presence
  end

  def communications_email
    preferred_email
  end

  # A person's own page shows their entire communication history — communications
  # bound to them by person_id (stamped at creation, so they survive an email
  # change) plus, for legacy rows created before that binding, anything addressed
  # to any of their current addresses (user login, email, email_2). Every other
  # record instead scopes to comms filed against itself (its `notifications`).
  def communications_scope
    emails = [ user&.email, email, email_2 ].compact_blank.uniq
    by_person = Notification.where(person_id: id)
    return by_person if emails.empty?

    emails.map { |address| Notification.email(address) }.reduce(by_person, :or)
  end

  # The person who owns an address, matched exactly across every place we store
  # one (login email, email, email_2). Used to bind a communication to its
  # recipient at creation.
  def self.find_by_any_email(address)
    return if address.blank?

    normalized = address.strip.downcase
    left_joins(:user)
      .where("LOWER(people.email) = :e OR LOWER(people.email_2) = :e OR LOWER(users.email) = :e", e: normalized)
      .first
  end

  def self.external_payer
    find_by(id: Setting.external_payer_person_id) ||
      find_or_create_by!(first_name: "External", last_name: "Payer")
  end

  remote_searchable_by :first_name, :last_name, :email, :legal_first_name, :email_2

  def self.remote_search(query, with_requests: false)
    return super(query) unless with_requests

    where(id: unscoped.remote_search(query).reorder(nil).select(:id))
      .or(where(id: unscoped.on_file_or_requested_name_email(query).select(:id)))
      .order(remote_search_columns.index_with { :asc })
      .matches_first(remote_search_columns.first, query)
  end

  def remote_search_label
    {
      id: id,
      label: preferred_email.present? ?
        "#{full_name_noting_deceased} (#{preferred_email})" :
        full_name_noting_deceased
    }
  end

  # Free-text "Other" sectors the person typed on registration forms, captured
  # as OtherResponse records (see EventRegistrationServices::PublicRegistration).
  # They can't be Sector records, so they're surfaced beside the sector tags —
  # only while pending or explicitly kept (dismissed/promoted ones drop off).
  def other_sector_responses
    other_responses.sectors.visible.order(:text)
  end

  # The age-range nested items in category position order for the cocoon chip
  # editor. Reads the same association the form's nested attributes build into, so
  # unsaved picks survive a failed save (and aren't primary-first — starring
  # shouldn't reshuffle them). Display surfaces lead with the primary instead.
  def age_range_items_ordered
    age_range_categorizable_items.sort_by { |item| [ item.category&.position || 0, item.category&.name.to_s ] }
  end

  private

  def lock_login_accounts
    User.where(person_id: id).find_each do |user|
      user.lock_access!(send_instructions: false) unless user.access_locked?
    end
  end

  # Count the in-memory set (not a DB query): nested attributes build the items in
  # one transaction, so a row-level check would see none persisted yet.
  def at_most_one_primary_age_range
    primary_count = age_range_categorizable_items.reject(&:marked_for_destruction?).count(&:is_primary?)
    return if primary_count <= 1

    errors.add(:base, "Only one age range can be marked as primary")
  end

  # Keep one tagging per age-range category. Prefer the persisted row, merge any
  # duplicate's primary flag onto the keeper, and drop the extras (destroy if
  # persisted, otherwise remove from the unsaved set).
  def dedupe_age_range_items
    live = age_range_categorizable_items.reject(&:marked_for_destruction?)
    live.group_by(&:category_id).each_value do |items|
      next if items.size <= 1

      keeper = items.find(&:persisted?) || items.first
      keeper.is_primary = true if items.any?(&:is_primary?)
      (items - [ keeper ]).each do |dup|
        dup.persisted? ? dup.mark_for_destruction : age_range_categorizable_items.delete(dup)
      end
    end
  end

  def normalize_names
    self.first_name = Person.normalize_name(first_name)
    self.last_name = Person.normalize_name(last_name)
    self.middle_name = Person.normalize_name(middle_name).presence
    self.legal_first_name = Person.normalize_name(legal_first_name).presence
    return if reject_matching_legal_first_name && (will_save_change_to_first_name? || will_save_change_to_legal_first_name?)

    self.legal_first_name = nil unless legal_first_name.nil? || legal_first_name_differs?(legal_first_name)
  end

  def legal_first_name_differs_from_first_name
    return if legal_first_name.nil? || legal_first_name_differs?(legal_first_name)

    errors.add(:legal_first_name, "matches the first name. To keep both, change the first name in the same save, or clear other first name.")
  end

  def destroy_memberships
    memberships.each do |membership|
      membership.skip_deletion_guard = true
      membership.destroy!
    end
  end

  def locked_name_is_fixed
    return unless will_save_change_to_first_name? || will_save_change_to_last_name?

    reason = lock_reason
    return unless reason

    errors.add(:base, "The #{first_name_was} #{last_name_was} record can't be renamed — #{reason}.")
  end

  def prevent_locked_destroy
    reason = lock_reason
    return unless reason

    errors.add(:base, "The #{full_name} record can't be deleted — #{reason}.")
    throw :abort
  end

  def unique_name_and_email_combination
    return unless first_name.present? && last_name.present?

    scope = Person.where(
      "LOWER(first_name) = ? AND LOWER(last_name) = ?",
      first_name.downcase,
      last_name.downcase
    )

    if email.present?
      scope = scope.where("LOWER(email) = ?", email.downcase)
    else
      scope = scope.where(email: [ nil, "" ])
    end

    scope = scope.where.not(id: id) if persisted?

    errors.add(:base, duplicate_name_message) if scope.exists?
  end

  # "This email" means nothing when the clash is over a blank or a placeholder, and whoever
  # is saving needs pointing at a placeholder this name doesn't already hold.
  def duplicate_name_message
    name = "#{first_name} #{last_name}"
    return "A person named #{name} with this email already exists" if email.present? && !placeholder_email?

    "A person named #{name} with #{email.presence || "no email"} already exists. Give this person " \
      "their own email address so the two can be told apart, or #{next_free_placeholder_email} if " \
      "they truly have none."
  end

  ## Consider adding additional person info to be saved on stripes customer records
  # def stripe_attributes(pay_customer)
  #   {
  #     address: {
  #       city: pay_customer.owner.city,
  #       country: pay_customer.owner.country
  #     },
  #     metadata: {
  #       pay_customer_id: pay_customer.id,
  #       user_id: id # or pay_customer.owner_id
  #     }
  #   }
  # end
end
