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
end
