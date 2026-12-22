class GrantPeriod < ApplicationRecord
  include Communicable, FilemakerCoded
  filemaker_archived_in FmFunding

  belongs_to :grant
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true
  has_many :scholarships, dependent: :restrict_with_error
  has_many :comments, -> { newest_first }, as: :commentable, dependent: :destroy
  accepts_nested_attributes_for :comments, allow_destroy: true, reject_if: proc { |attrs| attrs["body"].blank? }

  FORM_ATTRIBUTES = %i[id amount_dollars funds_received_on funds_allocation_deadline starts_on ends_on filemaker_code].freeze

  before_validation :copy_grant_terms, on: :create

  # Staff entering a period by hand must give its dates; imported and backfilled
  # periods may lack them, so this only runs in the :form context.
  FORM_CONTEXT = :form
  validates :starts_on, :ends_on, :funds_allocation_deadline, presence: true, on: FORM_CONTEXT
  validates :amount_cents, numericality: { greater_than_or_equal_to: 0 }
  validate :ends_after_start
  validate :amount_covers_scholarships_already_issued

  # Correlated subquery so the funds scopes stay flat WHERE clauses — no GROUP BY,
  # which would break will_paginate's count on the grants index.
  ALLOCATED_CENTS_SUBQUERY =
    "COALESCE((SELECT SUM(scholarships.amount_cents) FROM scholarships WHERE scholarships.grant_period_id = grant_periods.id AND scholarships.agreement_response_status <> 'declined'), 0)".freeze

  scope :with_funds_remaining, -> { where("grant_periods.amount_cents > #{ALLOCATED_CENTS_SUBQUERY}") }
  scope :fully_issued, -> { where("grant_periods.amount_cents <= #{ALLOCATED_CENTS_SUBQUERY}") }
  scope :latest_first, -> { order(Arel.sql("COALESCE(grant_periods.starts_on, grant_periods.funds_received_on, grant_periods.funds_allocation_deadline) DESC"), id: :desc) }
  STARTS_SQL = "COALESCE(grant_periods.starts_on, grant_periods.funds_received_on, grant_periods.funds_allocation_deadline)".freeze
  ENDS_SQL = "COALESCE(grant_periods.ends_on, grant_periods.funds_allocation_deadline, grant_periods.starts_on, grant_periods.funds_received_on)".freeze

  # Periods whose span touches the given dates; either end may be nil (open).
  # A period with no dates at all matches neither.
  scope :overlapping, ->(from, to) {
    scope = all
    scope = scope.where("#{ENDS_SQL} >= ?", from) if from
    scope = scope.where("#{STARTS_SQL} <= ?", to) if to
    scope
  }
  scope :by_deadline, -> { order(Arel.sql("grant_periods.funds_allocation_deadline IS NULL, grant_periods.funds_allocation_deadline ASC")) }

  # Periods offered in a scholarship's grant picker: every period with funds left,
  # plus the one this scholarship already draws from — it stays selectable when
  # this scholarship is what used it up, so deselecting remains possible.
  def self.selectable_for(scholarship)
    periods = with_funds_remaining.includes(grant: :funder).by_deadline.to_a
    connected = scholarship&.grant_period
    periods << connected if connected && periods.exclude?(connected)
    periods
  end

  def year
    (starts_on || funds_received_on || funds_allocation_deadline)&.year
  end

  # "2026", or "2025-26" for a period that runs into a later year.
  def label
    return if year.nil?

    end_year = ends_on&.year
    return year.to_s if end_year.nil? || end_year <= year

    end_year == year + 1 ? "#{year}-#{end_year.to_s.last(2)}" : "#{year}-#{end_year}"
  end

  def name_with_label
    [ grant&.name, label ].compact_blank.join(" · ")
  end

  # Picker label, e.g. "Annual Fund · 2026 (Acme Foundation)".
  def name_with_funder
    funder_name = grant&.funder_name
    funder_name.present? ? "#{name_with_label} (#{funder_name})" : name_with_label
  end

  # The next period of the same grant: dates a year on, the grant's current terms,
  # and no amount or received date yet.
  def following
    GrantPeriod.new(
      grant: grant,
      starts_on: starts_on&.next_year,
      ends_on: ends_on&.next_year,
      funds_allocation_deadline: funds_allocation_deadline&.next_year,
      eligibility_criteria: grant.eligibility_criteria,
      tasks: grant.tasks
    )
  end

  def amount_dollars
    amount_cents.to_d / 100 if amount_cents
  end

  def amount_dollars=(value)
    self.amount_cents = (value.to_d * 100).to_i if value.present?
  end

  # Sums the loaded association in memory when present, so lists that preload
  # scholarships pay no per-row SUM.
  def scholarships_total_cents
    return scholarships.reject(&:agreement_declined?).sum { |s| s.amount_cents.to_i } if scholarships.loaded?

    scholarships.not_declined.sum(:amount_cents)
  end

  def remaining_cents
    amount_cents.to_i - scholarships_total_cents
  end

  def eligibility_criteria_list
    text_to_list(eligibility_criteria)
  end

  def communications_email
    grant&.communications_email
  end

  def task_list
    text_to_list(tasks)
  end

  private

  # A period starts with the grant's terms unless its form supplied its own.
  def copy_grant_terms
    self.eligibility_criteria = grant&.eligibility_criteria if eligibility_criteria.nil?
    self.tasks = grant&.tasks if tasks.nil?
  end

  def ends_after_start
    return unless starts_on && ends_on && ends_on < starts_on
    return if implausible_edited_dates.any?

    errors.add(:ends_on, "must be on or after the start date")
  end

  # Scholarships already drawn from the period are committed, so its amount must
  # at least cover them.
  def amount_covers_scholarships_already_issued
    return if amount_cents.nil? || new_record?

    issued = scholarships_total_cents
    return if amount_cents >= issued

    errors.add(:amount_cents, "can't be less than the #{MoneyFormatter.dollars_from_cents(issued)} already awarded in scholarships")
  end

  def text_to_list(text)
    text.to_s.split("\n").map(&:strip).reject(&:blank?)
  end
end
