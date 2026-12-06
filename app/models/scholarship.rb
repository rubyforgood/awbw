class Scholarship < ApplicationRecord
  # Replaced by grant_period_id; stays until scripts/grant_periods has run in production.
  self.ignored_columns += %w[grant_id]

  include Communicable
  belongs_to :recipient, class_name: "Person"
  belongs_to :grant_period, optional: true
  has_one :grant, through: :grant_period
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true
  has_one :allocation, as: :source, dependent: :destroy
  has_many :comments, -> { newest_first }, as: :commentable, dependent: :destroy
  has_many :agreement_responses, -> { chronological }, class_name: "ScholarshipAgreementResponse", dependent: :destroy

  AGREEMENT_RESPONSE_STATUSES = %w[pending accepted declined support_requested].freeze

  # The registrants roster's Scholarship-status options that apply to a single award.
  STATUS_FILTER_OPTIONS = EventRegistration::SCHOLARSHIP_STATUS_FILTER_OPTIONS.reject { |_, value| value.in?(%w[ yes no ]) }.freeze

  # Statuses that stash the recipient's free-text note for the history row.
  REASON_BEARING_STATUSES = %w[declined support_requested].freeze

  accepts_nested_attributes_for :comments, allow_destroy: true, reject_if: proc { |attrs| attrs["body"].blank? }

  validates :amount_cents, numericality: { greater_than_or_equal_to: 0 }
  validates :agreement_response_status, inclusion: { in: AGREEMENT_RESPONSE_STATUSES }
  validate :recipient_must_match_allocation_registrant
  validate :allocation_must_be_valid
  validate :allocation_amount_change_must_fit
  validate :within_grant_period_budget, if: -> { grant_period && !agreement_declined? }

  # A support request is really "please revisit my amount," so an admin changing
  # the amount IS the response: reactivate the offer (back to pending) so the
  # recipient sees Agree / Request / Decline again. A decline, by contrast, only
  # reactivates via the explicit Re-offer action.
  before_update :reoffer_support_request_on_amount_change
  # Allocation is zero while declined, else the amount — keeps allocation-based totals correct.
  after_update :sync_allocation_amount, if: -> { saved_change_to_amount_cents? || saved_change_to_agreement_response_status? }
  after_update :log_agreement_response, if: -> { saved_change_to_agreement_response_status? }
  # An award can be created with the agreement toggle already on, which the update callback never sees.
  after_create :log_agreement_response, unless: :agreement_pending?
  after_create_commit :flag_event_registration_scholarship_requested

  scope :completed, -> { where(tasks_completed: true) }
  scope :agreement_signed, -> { where(agreement_response_status: "accepted") }
  scope :agreement_declined, -> { where(agreement_response_status: "declined") }
  # Declined awards drop out of every total.
  scope :not_declined, -> { where.not(agreement_response_status: "declined") }

  # The training this award paid for: the event behind the registration its
  # allocation funds, or the last one in its chain of transfers that still holds
  # money. Nil for a grant-first
  # award (no allocation yet) or one funding a CE registration / membership invoice.
  # Resolved through the recipient's own registrations (a transfer keeps the
  # registrant) so a list page that preloads event_registrations → event pays no
  # per-row query; walking allocatable.event would, since a polymorphic preload
  # can't reach the event.
  def event
    award_registration&.event
  end

  def award_registration
    return nil unless allocation&.allocatable_type == "EventRegistration"

    registrations = recipient&.event_registrations.to_a
    chain = [ registrations.find { |registration| registration.id == allocation.allocatable_id } ]
    current_id = allocation.allocatable_id
    while (moved = registrations.find { |registration| registration.transferred_from_registration_id == current_id })
      chain << moved
      current_id = moved.id
    end
    chain.drop(1).reverse.find(&:holding_money?) || chain.first
  end

  # The recipient survey stamps the registration the award counts toward.
  def survey_completed?
    award_registration&.post_survey_completed? || false
  end

  # Mirrors EventRegistration.scholarship_status for one award.
  def matches_status?(value)
    case value
    when "agreed" then agreement_signed?
    when "not_agreed" then agreement_pending? || agreement_support_requested?
    when "complete" then tasks_completed?
    when "incomplete" then !tasks_completed?
    when "survey_done" then survey_completed?
    when "survey_not_done" then survey_open? && !survey_completed?
    else true
    end
  end

  # Open once the recipient has signed and the training's survey has opened.
  def survey_open?
    !agreement_declined? && award_registration&.recipient_survey_available? || false
  end

  # Funding split (the app-wide convention, mirrored by EventDashboard and
  # EventRevenueFigures): externally funded = backed by a grant whose funder isn't
  # the org itself; org-subsidized = no grant, or a grant AWBW funded itself.
  # Callers rendering both sides can pass an already-loaded self_funded set to
  # avoid re-running Grant.self_funded_ids (a Setting.app_organization + pluck) per scope.
  # Declined awards are excluded (a decline funds nothing).
  scope :externally_funded, ->(self_funded = Grant.self_funded_ids) {
    not_declined.where(grant_period_id: GrantPeriod.where.not(grant_id: self_funded).select(:id))
  }
  scope :org_subsidized, ->(self_funded = Grant.self_funded_ids) {
    not_declined.where(grant_period_id: nil).or(not_declined.where(grant_period_id: GrantPeriod.where(grant_id: self_funded).select(:id)))
  }

  # Scholarships from grants a given funder (Person/Organization) gave — the
  # "funder" filter. A blank funder matches nothing.
  scope :from_funder, ->(funder) { from_grants(Grant.where(funder: funder)) }
  scope :from_grants, ->(grants) { where(grant_period_id: GrantPeriod.where(grant_id: grants.select(:id)).select(:id)) }

  # Scholarships whose dollars count toward the given events (see
  # ScholarshipDollarRegistrations), matching the scholarship report's totals.
  scope :for_events, ->(event_ids) {
    registration_ids = ScholarshipDollarRegistrations.new(EventRegistration.where(event_id: event_ids).ids).award_registration_ids
    source_ids = Allocation
      .where(allocatable_type: "EventRegistration", allocatable_id: registration_ids, source_type: "Scholarship")
      .select(:source_id)
    where(id: source_ids)
  }

  # Ids of events this relation's scholarships' dollars count toward — for
  # narrowing an event report to trainings a funder actually scholarshipped.
  def self.event_ids
    award_registration_ids = Allocation
      .where(allocatable_type: "EventRegistration", source_type: "Scholarship", source_id: all.select(:id))
      .pluck(:allocatable_id)
    dollars = ScholarshipDollarRegistrations.new(award_registration_ids)
    EventRegistration.where(id: award_registration_ids.map { |id| dollars.counting_registration_id(id) }).distinct.pluck(:event_id)
  end

  # `agreement_signed` reads/writes as a virtual boolean for the admin checkbox +
  # strong params: checking accepts, unchecking returns to pending.
  def agreement_pending? = agreement_response_status == "pending"
  def agreement_signed? = agreement_response_status == "accepted"
  def agreement_declined? = agreement_response_status == "declined"
  def agreement_support_requested? = agreement_response_status == "support_requested"
  alias_method :agreement_signed, :agreement_signed?

  def agreement_signed=(value)
    signed = ActiveModel::Type::Boolean.new.cast(value)
    if signed
      assign_agreement_response("accepted") unless agreement_signed?
    elsif agreement_signed?
      assign_agreement_response("pending")
    end
  end

  # Idempotent — a repeat accept is a no-op, so it logs no duplicate history row.
  def accept_agreement!(by: "recipient")
    return if agreement_signed?

    assign_agreement_response("accepted", by:)
    save!
  end

  def decline_agreement!(reason, by: "recipient")
    assign_agreement_response("declined", reason:, by:)
    save!
  end

  # The recipient asking for more support instead of accepting or declining: the
  # award stays live (allocation untouched, still counts in totals), and the
  # amount they/their employer can contribute is stashed for the history row.
  def request_additional_support!(contribution_cents:, reason: nil, by: "recipient")
    assign_agreement_response("support_requested", reason:, by:)
    @agreement_response_contribution_cents = contribution_cents
    save!
  end

  # Admin re-offering a declined award: back to pending, allocation re-funded.
  # Editing the amount alone no longer reactivates a decline.
  def reoffer_agreement!(by: "admin")
    return if agreement_pending?

    assign_agreement_response("pending", by:)
    save!
  end

  # Source for the responded-at date and decline reason (not stored on the
  # scholarship). Nil while pending with no response yet.
  def latest_agreement_response
    agreement_responses.loaded? ? agreement_responses.max_by(&:responded_at) : agreement_responses.chronological.last
  end

  def amount_dollars
    amount_cents.to_d / 100 if amount_cents
  end

  def amount_dollars=(value)
    self.amount_cents = (value.to_d * 100).to_i if value.present?
  end

  def communications_email
    recipient&.preferred_email
  end

  private

  def within_grant_period_budget
    return unless amount_cents

    available = [ grant_period.amount_cents.to_i - grant_period.scholarships.not_declined.where.not(id: id).sum(:amount_cents), 0 ].max
    return if amount_cents <= available

    errors.add(:base, :over_grant_period_budget, message: "Amount (#{MoneyFormatter.dollars_from_cents(amount_cents)}) is more than the " \
                                                          "#{MoneyFormatter.dollars_from_cents(available)} left in #{grant_period.name_with_label}.")
  end

  # A newly built allocation is only persisted by has_one autosave *after* the
  # parent saves, and Rails silently drops it (returning true from save) if it's
  # invalid. That left orphaned scholarships with no allocation — awarded per the
  # success flash, but invisible on the registration, which finds them through
  # allocations. Validate it up front so an over-owed amount fails the save with a
  # clear message. Scoped to a new allocation so unrelated re-saves of an existing
  # scholarship aren't blocked by an already-persisted (possibly legacy) allocation.
  def allocation_must_be_valid
    return unless allocation&.new_record?
    return if allocation.valid?

    allocation.errors.full_messages.each { |message| errors.add(:base, message) }
  end

  # A growing allocation must fit what the registration owes; shrinking always passes so legacy overages stay editable.
  def allocation_amount_change_must_fit
    return unless allocation&.persisted? && amount_cents
    return unless desired_allocation_amount > allocation.amount.to_i

    original = allocation.amount
    allocation.amount = desired_allocation_amount
    unless allocation.valid?
      allocation.errors.full_messages.each { |message| errors.add(:base, message) }
    end
  ensure
    # Leave the allocation untouched; sync_allocation_amount persists it after save.
    if original
      allocation.amount = original
      allocation.errors.clear
    end
  end

  def recipient_must_match_allocation_registrant
    return unless allocation&.allocatable.respond_to?(:registrant)

    if recipient != allocation.allocatable.registrant
      errors.add(:recipient, "must be the same person as the event registration's registrant")
    end
  end

  # Set the status in memory; stash reason + responder for the history row the
  # after_update callback writes (they live on the response, not the scholarship).
  def assign_agreement_response(status, reason: nil, by: "admin")
    self.agreement_response_status = status
    @agreement_response_reason = (REASON_BEARING_STATUSES.include?(status) ? reason.presence : nil)
    @agreement_response_by = by
  end

  # Only when the amount alone moves on a still-support-requested award — an
  # explicit status change in the same save (accept/decline toggle) wins. The
  # resulting status change logs a "pending" history row via the after_update.
  def reoffer_support_request_on_amount_change
    return unless amount_cents_changed?
    return if agreement_response_status_changed?
    return unless agreement_support_requested?

    self.agreement_response_status = "pending"
  end

  def sync_allocation_amount
    return unless allocation

    desired = desired_allocation_amount
    allocation.update!(amount: desired) unless allocation.amount == desired
  end

  # Allocation is zero while declined, else the amount.
  def desired_allocation_amount
    agreement_declined? ? 0 : amount_cents.to_i
  end

  def log_agreement_response
    agreement_responses.create!(
      status: agreement_response_status,
      reason: @agreement_response_reason,
      responded_at: Time.current,
      responder: @agreement_response_by.presence || "admin",
      responded_by: Current.user,
      amount_cents: amount_cents,
      contribution_cents: @agreement_response_contribution_cents
    )
    @agreement_response_reason = nil
    @agreement_response_by = nil
    @agreement_response_contribution_cents = nil
  end

  # When a scholarship is awarded against an event registration, the registration
  # should reflect that a scholarship was requested. We never clear this on delete:
  # removing an awarded scholarship doesn't undo the fact that one was requested.
  def flag_event_registration_scholarship_requested
    registration = allocation&.allocatable
    return unless registration.is_a?(EventRegistration)
    return if registration.scholarship_requested?

    registration.update!(scholarship_requested: true)
  end
end
