class Allocation < ApplicationRecord
  has_paper_trail
  belongs_to :source, polymorphic: true
  belongs_to :allocatable, polymorphic: true
  belongs_to :reverted, class_name: "Allocation", optional: true
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :updated_by, class_name: "User", optional: true

  has_one :revert_record, class_name: "Allocation", foreign_key: "reverted_id", inverse_of: :reverted

  validates :amount, numericality: true
  validates :allocatable_type, presence: true
  validates :allocatable_id, presence: true

  COST_ERRORS = {
    "EventRegistration" => {
      no_cost: "Cannot allocate to a free event.",
      fully_paid: "Event registration is already fully paid.",
      too_much: "Cannot allocate more than remaining event cost."
    },
    "ContinuingEducationRegistration" => {
      no_cost: "Cannot allocate to a CE registration with no cost.",
      fully_paid: "CE registration is already fully paid.",
      too_much: "Cannot allocate more than remaining CE cost."
    },
    "MembershipInvoice" => {
      no_cost: "Cannot allocate to a membership invoice with no cost.",
      fully_paid: "Membership invoice is already fully paid.",
      too_much: "Cannot allocate more than the remaining membership balance."
    }
  }.freeze

  validate :reverted_requires_positive_amount, :negative_cannot_be_reverted
  validate :within_allocatable_cost, if: -> { allocatable.is_a?(Registerable) }
  validate :no_manual_allocation_during_checkout, if: -> { allocatable.is_a?(MembershipInvoice) }

  STRIPE_SOURCE = "stripe".freeze
  DISCOUNT_CODE_SOURCE = "discount_code".freeze
  SYSTEM_SOURCE = "system".freeze

  after_create :adjust_source_remaining
  after_create :clear_membership_payment_in_progress
  after_create -> { @unattended = Current.user.nil? && Current.source.nil? }
  after_create_commit :log_unattended_create, if: -> { @unattended }

  def clear_membership_payment_in_progress
    return unless allocatable.is_a?(MembershipInvoice)

    allocatable.clear_payment_in_progress!
  end

  # Allocations made with no one signed in (a Stripe charge processed in a job, a discount code
  # used by a logged-out registrant) are logged here, credited to the payer or registrant.
  def log_unattended_create
    payload = Analytics::EventBuilder.lifecycle("create", self)[:properties]
      .merge(create_event_snapshot, source: unattended_source)
    credited = source.try(:person) || allocatable.try(:registrant)
    Ahoy::Tracker.new(user: credited&.user).track("create.allocation", payload)
  rescue StandardError => e
    Rails.error.report(e, handled: true, source: "allocation.unattended_log", context: { allocation_id: id })
  end

  def adjust_source_remaining
    return unless source.is_a?(Payment)

    source.update!(amount_cents_remaining: source.amount_cents_remaining - amount)
  end

  def reverted?
    reverted_id.present?
  end

  def amount_dollars
    amount.to_d / 100 if amount
  end

  def amount_dollars=(value)
    self.amount = (value.to_d * 100).to_i if value.present?
  end

  scope :by_source_type, ->(types) {
    return if types.blank?
    types = types.split(",") if types.is_a?(String)
    types = types.reject(&:blank?)
    return unless types.present?

    payment_types = types.select { |t| %w[CashPayment CheckPayment ExternalProcessorPayment].include?(t) }
    non_payment_types = types - payment_types

    conditions = []
    binds = []

    if payment_types.any?
      conditions << "(source_type = 'Payment' AND EXISTS (SELECT 1 FROM payments WHERE payments.id = allocations.source_id AND payments.type IN (?)))"
      binds << payment_types
    end

    non_payment_types.each do |type|
      conditions << "(source_type = ?)"
      binds << type
    end

    where(conditions.join(" OR "), *binds) if conditions.any?
  }
  scope :by_allocatable_type, ->(type) { where(allocatable_type: type) if type.present? }
  scope :has_reverted, ->(value) {
    case value
    when "yes" then where("reverted_id IS NOT NULL OR amount < 0")
    when "no" then where("reverted_id IS NULL AND amount >= 0")
    end
  }
  scope :by_allocatable_id, ->(allocatable_type, allocatable_id) {
    where(allocatable_type: allocatable_type, allocatable_id: allocatable_id) if allocatable_type.present? && allocatable_id.present?
  }

  def self.search_by_params(params)
    results = all
    results = results.by_source_type(params[:source_type]) if params[:source_type].present?
    results = results.by_allocatable_type(params[:allocatable_type]) if params[:allocatable_type].present?
    results = results.has_reverted(params[:has_reverted]) if params[:has_reverted].present? && params[:has_reverted] != "all"
    if params[:payer_type].present? || params[:person_id].present? || params[:organization_id].present?
      payment_ids = Payment.all
      payment_ids = payment_ids.where(payer_type: params[:payer_type]) if params[:payer_type].present?
      payment_ids = payment_ids.where(person_id: params[:person_id]) if params[:person_id].present?
      payment_ids = payment_ids.where(organization_id: params[:organization_id]) if params[:organization_id].present?
      results = results.where("source_type LIKE ? AND source_id IN (?)", "%Payment", payment_ids.select(:id))
    end
    results = results.by_allocatable_id(params[:allocatable_type], params[:allocatable_id]) if params[:allocatable_type].present? && params[:allocatable_id].present?
    results
  end

  private

  def unattended_source
    case source
    when ExternalProcessorPayment then STRIPE_SOURCE
    when Discount then DISCOUNT_CODE_SOURCE
    else SYSTEM_SOURCE
    end
  end

  def no_manual_allocation_during_checkout
    return if source.is_a?(ExternalProcessorPayment)
    return unless allocatable.payment_in_progress?

    errors.add(:base,
      "A payment is already in progress for this invoice. " \
      "Wait for the online checkout to expire before recording a manual payment or credit.")
  end

  # Checked against the balance a transfer carries, so money on the destination counts here too.
  def within_allocatable_cost
    messages = COST_ERRORS.fetch(allocatable_type)
    billing = allocatable.billing_registration
    cost_cents = billing.cost_cents.to_i

    if cost_cents <= 0
      errors.add(:base, messages[:no_cost])
      return
    end

    return unless amount.to_i > 0
    # Lowering an allocation can't overshoot further — and is how an overage gets fixed.
    return if persisted? && amount.to_i <= amount_was.to_i

    other_total = billing.allocations_sum
    other_total -= amount_was if persisted?

    if other_total >= cost_cents
      errors.add(:base, messages[:fully_paid])
    elsif other_total + amount > cost_cents
      remaining = cost_cents - other_total
      errors.add(:base, "#{messages[:too_much]} Remaining: #{MoneyFormatter.dollars_from_cents(remaining)}")
    end
  end

  def reverted_requires_positive_amount
    if reverted_id.present? && amount.to_i < 0
      errors.add(:reverted_id, "must be on a positive amount allocation")
    end
  end

  def negative_cannot_be_reverted
    if amount.to_i < 0 && reverted_id.present?
      errors.add(:amount, "cannot be negative when reverting another allocation")
    end
  end
end
