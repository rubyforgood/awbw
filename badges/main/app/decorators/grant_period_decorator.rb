class GrantPeriodDecorator < ApplicationDecorator
  # Short remaining balance for the grant picker, e.g. "$750" or "$12.5k".
  def remaining_compact
    MoneyFormatter.compact_from_cents(object.remaining_cents)
  end

  def amount_compact
    MoneyFormatter.compact_from_cents(object.amount_cents)
  end

  # The picker pill's title, e.g. "$750 of $12.5k available".
  def funds_remaining_summary
    "#{remaining_compact} of #{amount_compact} available"
  end

  # Pill for what's left to award: green while money remains, grey once spent,
  # red when awards add up to more than the amount.
  def remaining_chip
    cents = object.remaining_cents
    tone = if cents.positive?
      "border-green-200 bg-green-50 text-green-800"
    elsif cents.zero?
      "border-gray-200 bg-gray-100 text-gray-600"
    else
      "border-red-200 bg-red-50 text-red-700"
    end
    label = cents.zero? ? "None left" : "#{h.dollars_from_cents(cents, always_cents: true)} left"
    h.tag.span(label, class: "inline-flex items-center whitespace-nowrap rounded-full border px-2 py-0.5 text-xs font-semibold tabular-nums #{tone}")
  end
end
