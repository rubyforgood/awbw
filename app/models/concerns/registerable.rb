module Registerable
  extend ActiveSupport::Concern

  # Includers must:
  #   - have an `allocations` association (as: :allocatable)
  #   - respond to `cost_cents` (EventRegistration delegates to event.cost_cents;
  #     ContinuingEducationRegistration has its own column)
  #   - respond to `registrant`
  #

  # The record whose balance this one's allocations settle. EventRegistration
  # overrides it so a transferred-out reg settles its destination's shared balance.
  def billing_registration = self

  # Total covered by every allocation — payments, discounts, scholarships.
  def allocations_sum
    return allocations.to_a.sum(&:amount) if allocations.loaded?
    allocations.sum(:amount)
  end

  # Cash only (excludes scholarships and discounts).
  def payments_sum
    return allocations.to_a.select { |a| a.source_type == Payment.polymorphic_name }.sum(&:amount) if allocations.loaded?
    allocations.where(source_type: Payment.polymorphic_name).sum(:amount)
  end

  # True once actual money has been received (cash, check, or card) — as opposed
  # to a balance settled purely by scholarship or discount. Gates the receipt and
  # W-9, which only apply once a real payment is on file.
  def payment_received?
    payments_sum.positive?
  end

  # Comp/discount coverage only (excludes payments and scholarships).
  def discount_sum
    return allocations.to_a.select { |a| a.source_type == "Discount" }.sum(&:amount) if allocations.loaded?
    allocations.where(source_type: "Discount").sum(:amount)
  end

  def scholarship_sum
    return allocations.to_a.select { |a| a.source_type == "Scholarship" }.sum(&:amount) if allocations.loaded?
    allocations.where(source_type: "Scholarship").sum(:amount)
  end

  def discounted?
    return allocations.to_a.any? { |a| a.source_type == "Discount" } if allocations.loaded?
    allocations.where(source_type: "Discount").exists?
  end

  def remaining_cost
    [ cost_cents.to_i - allocations_sum, 0 ].max
  end

  # What would still be owed if one source's allocation were taken away — e.g. a
  # scholarship the recipient hasn't accepted yet, which is already allocated.
  def remaining_cost_without(source)
    [ cost_cents.to_i - (allocations_sum - allocated_from(source)), 0 ].max
  end

  def allocated_from(source)
    allocations.to_a.select { |a| a.source == source }.sum(&:amount)
  end

  # A free (or zero-cost) registration is paid by definition.
  def paid_in_full?
    return true if cost_cents.to_i <= 0
    allocations_sum >= cost_cents.to_i
  end

  def partially_paid?
    !paid_in_full? && payments_sum.to_i.positive?
  end

  # True when more has been allocated (payments, scholarships, discounts) than the
  # record costs — an overage an admin needs to reconcile. A merge combining two paid
  # records onto one, or a $0 cost still carrying a payment, can produce it.
  def over_allocated?
    allocations_sum > cost_cents.to_i
  end

  # Cents allocated beyond the cost — 0 unless over-allocated.
  def over_allocation_cents
    [ allocations_sum - cost_cents.to_i, 0 ].max
  end
end
