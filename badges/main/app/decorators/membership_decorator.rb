class MembershipDecorator < ApplicationDecorator
  def page_title_label
    [ "Membership", (h.person_name(person) if person) ].compact_blank.join(" · ")
  end

  def cost_label
    return "Standard (#{h.dollars_from_cents(Membership.annual_cost_cents)})" if cost_cents.nil?

    "Locked at #{h.dollars_from_cents(cost_cents)}"
  end

  def coverage_label
    return "Membership starts:" if upcoming?

    active? ? "Membership good through:" : "Membership ended:"
  end

  def coverage_date
    upcoming? ? start_date : end_date
  end

  def status_label
    return "Upcoming" if upcoming?
    return "Active, ending #{end_date.strftime("%b %-d, %Y")}" if active? && renewal_off?
    return "Active, renewing" if active?

    "Ended"
  end

  def status_tooltip
    return "Membership starts #{start_date.strftime("%b %-d, %Y")}." if upcoming?
    return "Renewal is off, so automatic payments are off. Membership ends #{end_date.strftime("%b %-d, %Y")}." if active? && renewal_off?
    return "Current membership covers today." if active?

    "Membership term ended #{end_date.strftime("%b %-d, %Y")}."
  end

  def status_classes
    return "bg-blue-50 text-blue-700 border-blue-200" if upcoming?
    return "bg-amber-50 text-amber-700 border-amber-200" if active? && renewal_off?
    return "bg-green-50 text-green-700 border-green-200" if active?

    "bg-gray-50 text-gray-600 border-gray-200"
  end

  def payment_label
    return "Upcoming" if upcoming?
    return "Balance due" if owes?

    "Paid"
  end

  def payment_badge? = !upcoming?

  def payment_tooltip
    return "This membership has not started yet." if upcoming?
    return "One or more invoices have an outstanding balance." if owes?

    "No unpaid invoices."
  end

  def payment_classes
    return "bg-blue-50 text-blue-700 border-blue-200" if upcoming?
    return "bg-amber-50 text-amber-700 border-amber-200" if owes?

    "bg-green-50 text-green-700 border-green-200"
  end

  def autopay_label(has_card:)
    return "On" if autopay_on? && has_card
    return "Needs card" if autopay_on?

    "Off"
  end

  def autopay_tooltip(has_card:)
    return "Automatic payments are on and a card is on file. We'll charge your saved card before an invoice is due." if autopay_on? && has_card
    return "Automatic payments are on, but no card is available." if autopay_on?

    "Automatic payments are off. Invoices must be paid manually."
  end

  def autopay_classes(has_card:)
    return "bg-green-50 text-green-700 border-green-200" if autopay_on? && has_card
    return "bg-amber-50 text-amber-700 border-amber-200" if autopay_on?

    "bg-gray-50 text-gray-600 border-gray-200"
  end

  def auto_renewal_label
    renewal_on? ? "on" : "off"
  end

  def renewal_tooltip
    renewal_on? ? "A new invoice is issued each year." : "No new invoices will be issued. Automatic payments are off. Existing invoices remain payable."
  end

  def period_label
    return if start_date.blank? || end_date.blank?

    "#{start_date.strftime('%b %-d, %Y')} – #{end_date.strftime('%b %-d, %Y')}"
  end
end
