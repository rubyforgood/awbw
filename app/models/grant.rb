class Grant < ApplicationRecord
  include TagFilterable
  include Communicable

  belongs_to :funder, polymorphic: true, optional: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true

  has_many :comments, -> { newest_first }, as: :commentable, dependent: :destroy
  accepts_nested_attributes_for :comments, allow_destroy: true, reject_if: proc { |attrs| attrs["body"].blank? }

  has_many :scholarships, dependent: :restrict_with_error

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

  validates :name, presence: true
  validates :amount_cents, numericality: { greater_than_or_equal_to: 0 }
  validates :funder_type, inclusion: { in: FUNDER_TYPES }, allow_nil: true
  validate :funder_present
  validate :amount_covers_scholarships_already_issued
  validate :one_per_series_each_year

  # A year, or a fiscal-year span like "2025/2026" or "2025-26".
  YEAR_PATTERN = %r{\b(?<start>(?:19|20)\d{2})(?:(?<separator>\s*[/\-–]\s*)(?<end>(?:19|20)?\d{2}))?\b}

  # Matches on the name minus any year, word by word, so "Annual Fund 2026"
  # finds every year of that grant whether or not its name carries a year.
  def self.named_like(query)
    words = query.to_s.gsub(YEAR_PATTERN, " ").scan(/[[:alnum:]'&-]+/)
    words = [ query.to_s.strip ] if words.empty?
    words.reduce(all) { |scope, word| scope.where("grants.name LIKE ?", "%#{sanitize_sql_like(word)}%") }
  end

  # The grants a scholarship report is narrowed to by its funder and grant
  # filters, or nil when neither is set (the report isn't narrowed by grant).
  def self.for_report(funder: nil, series: nil)
    return series.series_grants if series
    return if funder.blank?

    where(funder: funder)
  end

  # One grant per recurring series (same funder, same name minus the year) —
  # the options of the reports' Grant filter.
  def self.series_representatives
    includes(:funder)
      .order(funds_received_on: :desc, funds_allocation_deadline: :desc)
      .to_a
      .uniq(&:series_key)
      .sort_by { |grant| grant.series_label.downcase }
  end

  # The name with any year taken out, e.g. "Annual Fund (2025)" → "Annual Fund".
  def base_name
    name.to_s.gsub(/[(\[]?\s*#{YEAR_PATTERN.source}\s*[)\]]?/, " ").squish.sub(/\A[\s\-–—·:,]+|[\s\-–—·:,]+\z/, "")
  end

  # Grants in the same series are the yearly renewals of one funder's grant.
  def series_key
    [ funder_type, funder_id, base_name.downcase ]
  end

  def series_label
    funder_name.present? ? "#{base_name} (#{funder_name})" : base_name
  end

  # Every year of this grant: the funder's grants sharing its name minus the year.
  def series_grants
    Grant.where(id: Grant.where(funder_type: funder_type, funder_id: funder_id).select { |grant| grant.series_key == series_key })
  end

  scope :by_deadline, -> { order(Arel.sql("funds_allocation_deadline IS NULL, funds_allocation_deadline ASC")) }

  # Ids of grants the org (AWBW) funded itself — treated as org subsidy, not
  # external funding, by the scholarship funding split. Empty when the AWBW org
  # isn't on file, collapsing the split back to grant-present vs grant-absent.
  def self.self_funded_ids
    where(funder: Setting.app_organization).ids
  end

  # Total scholarship draws against a grant, as a correlated subquery. Used by the
  # funds scopes so they stay flat WHERE clauses — no GROUP BY/HAVING, which would
  # break will_paginate's total_entries count on the paginated index.
  ALLOCATED_CENTS_SUBQUERY =
    "COALESCE((SELECT SUM(scholarships.amount_cents) FROM scholarships WHERE scholarships.grant_id = grants.id AND scholarships.agreement_response_status <> 'declined'), 0)".freeze

  # Grants that still have unallocated funds (grant amount exceeds the sum of
  # scholarships drawn against them).
  scope :with_funds_remaining, -> { where("grants.amount_cents > #{ALLOCATED_CENTS_SUBQUERY}") }

  # Grants whose full amount has been issued as scholarships (nothing left to
  # award) — the complement of with_funds_remaining.
  scope :fully_issued, -> { where("grants.amount_cents <= #{ALLOCATED_CENTS_SUBQUERY}") }

  # Task-completion filters keyed off the grant's scholarships. "Outstanding"
  # means at least one scholarship still has incomplete tasks; "all completed"
  # means the grant has scholarships and none are outstanding. The subqueries
  # exclude grant-less scholarships (grant_id IS NULL) — a stray NULL in the
  # NOT IN set below would otherwise make all_tasks_completed match nothing.
  scope :tasks_outstanding, -> {
    where(id: Scholarship.not_declined.where(tasks_completed: false).where.not(grant_id: nil).select(:grant_id))
  }
  scope :all_tasks_completed, -> {
    where(id: Scholarship.not_declined.where.not(grant_id: nil).select(:grant_id))
      .where.not(id: Scholarship.not_declined.where(tasks_completed: false).where.not(grant_id: nil).select(:grant_id))
  }

  # Grants offered in a scholarship's "Funded by grant" picker: every grant with
  # funds left, plus the one this scholarship is already drawn from — that grant
  # stays selectable even when fully allocated, since this scholarship is what
  # exhausted it and deselecting it should remain possible.
  def self.selectable_for(scholarship)
    # Eager-load the polymorphic funder: the picker renders name_with_funder (→
    # funder_name → funder) for every grant, which is an N+1 without this.
    grants = with_funds_remaining.includes(:funder).by_deadline.to_a
    connected = scholarship&.grant
    grants << connected if connected && grants.exclude?(connected)
    grants
  end

  # Money is stored in cents; expose a dollar-based accessor for forms and display.
  def amount_dollars
    amount_cents.to_d / 100 if amount_cents
  end

  def amount_dollars=(value)
    self.amount_cents = (value.to_d * 100).to_i if value.present?
  end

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
  def communications_email
    funder&.try(:preferred_email) || funder&.try(:email)
  end

  # The grant's cycle year, read from its dates: when the funds arrived, else the
  # allocation deadline. Nil until either is set.
  def year
    (funds_received_on || funds_allocation_deadline)&.year
  end

  # The name with its cycle year (e.g. "Annual Fund · 2026"), so a grant that
  # recurs each year needn't carry the year in its name. A name that already
  # says the year is left alone.
  def name_with_year
    return name if year.nil? || name.to_s.include?(year.to_s)

    "#{name} · #{year}"
  end

  # Display label for dropdowns: the grant name and year with its funder in
  # parens (e.g. "Annual Fund · 2026 (Acme Foundation)") so awarders can tell
  # apart grants that share a name.
  def name_with_funder
    funder_name.present? ? "#{name_with_year} (#{funder_name})" : name_with_year
  end

  # An unsaved copy for the grant's next cycle: same funder, terms and tags, the
  # allocation deadline a year on, and no amount or received date yet (those are
  # the new year's to fill in). A year in the name moves forward with it.
  def renewal
    Grant.new(
      name: name_a_year_on,
      funder: funder,
      funder_display_name: funder_display_name,
      description: description,
      eligibility_criteria: eligibility_criteria,
      tasks: tasks,
      planned_giving: planned_giving,
      in_memoriam: in_memoriam,
      funds_allocation_deadline: funds_allocation_deadline&.next_year,
      sector_ids: sector_ids,
      category_ids: category_ids
    )
  end

  # Every year in the name moved forward one: "2025/2026" → "2026/2027", "2025-26" → "2026-27".
  def name_a_year_on
    name.to_s.gsub(YEAR_PATTERN) do
      match = Regexp.last_match
      span_end = match[:end] && format("%0#{match[:end].length}d", (match[:end].to_i + 1) % (10**match[:end].length))
      "#{match[:start].to_i + 1}#{match[:separator]}#{span_end}"
    end
  end

  # Tag ids the form shows checked: the stashed ones on an unsaved grant (a
  # renewal, or a create that failed validation), the saved ones otherwise.
  def selected_sector_ids
    new_record? ? Array(@pending_sector_ids).compact_blank.map(&:to_i) : sector_ids
  end

  def selected_category_ids
    new_record? ? Array(@pending_category_ids).compact_blank.map(&:to_i) : category_ids
  end

  # Total scholarship draws against this grant. Sums the already-loaded
  # association in memory when present (the index eager-loads :scholarships) to
  # avoid a per-row SQL SUM; otherwise issues a single aggregate query.
  def scholarships_total_cents
    return scholarships.reject(&:agreement_declined?).sum { |s| s.amount_cents.to_i } if scholarships.loaded?

    scholarships.not_declined.sum(:amount_cents)
  end

  def remaining_cents
    amount_cents.to_i - scholarships_total_cents
  end

  def remaining_dollars
    remaining_cents.to_d / 100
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

  # A grant's amount can't be lowered below what has already been awarded against
  # it — the scholarships are committed, so the grant must at least cover them.
  # Mirrors Scholarship#within_grant_budget from the other side of the ledger.
  def amount_covers_scholarships_already_issued
    return unless amount_cents

    issued = scholarships_total_cents
    if amount_cents < issued
      errors.add(:amount_cents, "can't be less than the #{MoneyFormatter.dollars_from_cents(issued)} already awarded in scholarships")
    end
  end

  # A funder's grant name (minus the year) is unique within a year: that's what
  # tells the yearly rows of a recurring grant apart.
  def one_per_series_each_year
    return if funder.blank? || name.blank?

    taken = Grant.where(funder_type: funder_type, funder_id: funder_id).where.not(id: id)
                 .any? { |grant| grant.series_key == series_key && grant.year == year }
    return unless taken

    errors.add(:name, year ? "is already used for this funder's #{year} grant" : "is already used for this funder — add the grant's dates")
  end

  def text_to_list(text)
    text.to_s.split("\n").map(&:strip).reject(&:blank?)
  end
end
