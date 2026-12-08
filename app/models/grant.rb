class Grant < ApplicationRecord
  include TagFilterable
  include Communicable

  belongs_to :funder, polymorphic: true, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true

  has_many :comments, -> { newest_first }, as: :commentable, dependent: :destroy
  accepts_nested_attributes_for :comments, allow_destroy: true, reject_if: proc { |attrs| attrs["body"].blank? }

  has_many :grant_periods, -> { latest_first }, dependent: :destroy, inverse_of: :grant
  has_many :scholarships, through: :grant_periods
  accepts_nested_attributes_for :grant_periods

  has_many :sectorable_items, dependent: :destroy, inverse_of: :sectorable, as: :sectorable
  has_many :sectors, through: :sectorable_items
  has_many :categorizable_items, dependent: :destroy, inverse_of: :categorizable, as: :categorizable
  has_many :categories, through: :categorizable_items
  has_many :category_types, through: :categories

  has_one :primary_asset, -> { where(type: "PrimaryAsset") },
          as: :owner, class_name: "PrimaryAsset", dependent: :destroy
  has_many :gallery_assets, -> { where(type: "GalleryAsset") },
           as: :owner, class_name: "GalleryAsset", dependent: :destroy
  has_many :assets, as: :owner, dependent: :destroy

  accepts_nested_attributes_for :primary_asset, reject_if: :all_blank, allow_destroy: true
  accepts_nested_attributes_for :gallery_assets, reject_if: :all_blank, allow_destroy: true

  # Grants have no publish lifecycle — they're admin-only and always visible to
  # their audience. This no-op `published` scope satisfies the shared taggings
  # machinery (the matrix heatmap, Sector/Category#has_published_taggings, and the
  # tagged-index deep link), which calls `.published` on every TAGGABLE_META klass.
  scope :published, ->(*) { all }

  # Defer sector/category assignment on new records: the form submits sector_ids/
  # category_ids, but the polymorphic join rows need the grant's id, so we stash
  # them and attach after_create. Mirrors Workshop.
  attr_accessor :pending_sector_ids, :pending_category_ids
  after_create :assign_pending_associations

  FUNDER_TYPES = %w[Organization Person].freeze
  YEAR_IN_NAME = /\b(19|20)\d{2}\b/

  validates :name, presence: true, uniqueness: { scope: [ :funder_type, :funder_id ], case_sensitive: false, message: "is already used for this funder" }
  validates :funder_type, inclusion: { in: FUNDER_TYPES }, allow_nil: true
  validate :funder_present
  before_destroy :keep_if_scholarships_awarded, prepend: true

  # The grants a scholarship report is narrowed to by its funder and grant
  # filters, or nil when neither is set (the report isn't narrowed by grant).
  def self.for_report(funder: nil, grant: nil)
    return where(id: grant.id) if grant
    return if funder.blank?

    where(funder: funder)
  end

  FUNDER_NAME_SQL = "COALESCE(NULLIF(grants.funder_display_name, ''), " \
                    "(SELECT organizations.name FROM organizations WHERE grants.funder_type = 'Organization' AND organizations.id = grants.funder_id), " \
                    "(SELECT CONCAT(people.first_name, ' ', people.last_name) FROM people WHERE grants.funder_type = 'Person' AND people.id = grants.funder_id))".freeze
  scope :by_name, -> { order(:name) }
  scope :funds_remaining_first, -> {
    order(Arel.sql("EXISTS (SELECT 1 FROM grant_periods WHERE grant_periods.grant_id = grants.id " \
                   "AND grant_periods.amount_cents > #{GrantPeriod::ALLOCATED_CENTS_SUBQUERY}) DESC"), :name)
  }
  scope :by_deadline, -> {
    order(Arel.sql("(SELECT MIN(grant_periods.funds_allocation_deadline) FROM grant_periods WHERE grant_periods.grant_id = grants.id) IS NULL, (SELECT MIN(grant_periods.funds_allocation_deadline) FROM grant_periods WHERE grant_periods.grant_id = grants.id) ASC"))
  }

  # Ids of grants the org (AWBW) funded itself — treated as org subsidy, not
  # external funding, by the scholarship funding split. Empty when the AWBW org
  # isn't on file, collapsing the split back to grant-present vs grant-absent.
  def self.self_funded_ids
    where(funder: Setting.app_organization).ids
  end

  # Grants with at least one period that still has unallocated funds.
  scope :with_funds_remaining, -> { where(id: GrantPeriod.with_funds_remaining.select(:grant_id)) }

  # Grants whose every period is fully awarded — the complement of with_funds_remaining.
  scope :fully_issued, -> { where.not(id: GrantPeriod.with_funds_remaining.select(:grant_id)) }

  # "Outstanding" = at least one scholarship still has incomplete tasks; "all
  # completed" = the grant has scholarships and none are outstanding.
  scope :tasks_outstanding, -> {
    where(id: GrantPeriod.where(id: Scholarship.not_declined.where(tasks_completed: false).select(:grant_period_id)).select(:grant_id))
  }
  scope :all_tasks_completed, -> {
    where(id: GrantPeriod.where(id: Scholarship.not_declined.select(:grant_period_id)).select(:grant_id))
      .where.not(id: GrantPeriod.where(id: Scholarship.not_declined.where(tasks_completed: false).select(:grant_period_id)).select(:grant_id))
  }

  # Resolve the polymorphic funder from a signed global id, mirroring the
  # GlobalID pattern used for scholarship allocatables.
  def funder_sgid
    funder&.to_signed_global_id&.to_s
  end

  def funder_sgid=(sgid)
    self.funder = GlobalID::Locator.locate_signed(sgid) if sgid.present?
  end

  # Human-readable name of the grant's funder. An optional display name overrides
  # the linked person/organization — it's what shows on scholarship tickets, so a
  # grant can read as its funding org (e.g. a foundation or family fund) even when
  # the linked funder record is an individual contact.
  def funder_name
    funder_display_name.presence || funder&.try(:full_name) || funder&.try(:name) || funder&.to_s
  end

  # Address a logged communication is "to" — the funder (a Person has a
  # preferred_email; an Organization has a plain email).
  def year_in_name?
    name.to_s.match?(YEAR_IN_NAME)
  end

  def communications_email
    funder&.try(:preferred_email) || funder&.try(:email)
  end

  def name_with_funder
    funder_name.present? ? "#{name} (#{funder_name})" : name
  end

  def build_first_period
    grant_periods.first || grant_periods.build
  end

  # The period the next scholarship most likely draws from: the latest one with
  # funds left, else the latest.
  def current_period
    periods = grant_periods.to_a
    periods.find { |period| period.remaining_cents.positive? } || periods.first
  end

  # Tag ids the form shows checked: the stashed ones on an unsaved grant (a
  # renewal, or a create that failed validation), the saved ones otherwise.
  def selected_sector_ids
    new_record? ? Array(@pending_sector_ids).compact_blank.map(&:to_i) : sector_ids
  end

  def selected_category_ids
    new_record? ? Array(@pending_category_ids).compact_blank.map(&:to_i) : category_ids
  end

  def amount_cents
    grant_periods.sum { |period| period.amount_cents.to_i }
  end

  def scholarships_total_cents
    grant_periods.sum(&:scholarships_total_cents)
  end

  def remaining_cents
    amount_cents - scholarships_total_cents
  end

  # Criteria and tasks are stored as newline-separated text; expose them as
  # trimmed lists for display.
  def eligibility_criteria_list
    text_to_list(eligibility_criteria)
  end

  def task_list
    text_to_list(tasks)
  end

  # Defer association assignment until after save on new records (see
  # pending_* accessors above); update existing records directly.
  def sector_ids=(ids)
    new_record? ? @pending_sector_ids = ids : super
  end

  def category_ids=(ids)
    new_record? ? @pending_category_ids = ids : super
  end

  private

  # The funder is chosen through the virtual funder_sgid field, so attach the
  # "no funder picked" error there — that's the input the form renders, so the
  # error shows inline on the field, not just in the summary.
  def funder_present
    errors.add(:funder_sgid, "must be selected") if funder.blank?
  end

  def assign_pending_associations
    return unless @pending_sector_ids || @pending_category_ids

    if @pending_sector_ids
      self.sectors = Sector.where(id: @pending_sector_ids)
      @pending_sector_ids = nil
    end

    if @pending_category_ids
      self.categories = Category.where(id: @pending_category_ids)
      @pending_category_ids = nil
    end
  end

  def keep_if_scholarships_awarded
    return unless scholarships.exists?

    errors.add(:base, "Can't delete a grant that has scholarships awarded from it")
    throw :abort
  end

  def text_to_list(text)
    text.to_s.split("\n").map(&:strip).reject(&:blank?)
  end
end
