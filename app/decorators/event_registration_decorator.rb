class EventRegistrationDecorator < ApplicationDecorator
  def page_title_label
    [ (h.person_name(registrant) if registrant), event&.decorate&.compact_label ].compact_blank.join(" · ")
  end

  # The people merge preview's warning that this registration's ticket link dies with it,
  # with both registrations' email histories ([sent_count, emails carrying the link]) so
  # the admin sees who loses what without swapping.
  def ticket_merge_note(history, kept:, kept_history:)
    kept_summary = (kept.decorate.ticket_email_summary(*kept_history, outcome: "Keeps working") if kept.slug.present?)
    next_step = (kept.decorate.resend_ticket_step(already_sent: kept_history.last.any?) if history.last.any? && kept.slug.present?)

    h.merge_note("One ticket link stops working after the merge:",
      [ ticket_email_summary(*history, outcome: "Stops working"), kept_summary, next_step ])
  end

  # Points the admin at this ticket's "Resend confirmation email" button, which emails the working link.
  def resend_ticket_step(already_sent:)
    ticket = h.link_to("kept ticket", h.registration_ticket_path(slug), target: "_blank", rel: "noopener", class: "underline")
    h.safe_join([ already_sent ? "Next, if needed: open the " : "Next: open the ", ticket,
      " and click Resend confirmation email so they have the working link." ])
  end

  # The merge preview's prompt to pick which of two ticket links survives, from
  # { registration => [emails sent to the registrant, the delivered ones that carried its link] }.
  def self.ticket_choice_note(emails_by_registration)
    h.merge_note("Only one ticket link survives the merge — pick it under Ticket link. The other stops working.",
      emails_by_registration.map { |registration, (sent_count, emails)| registration.decorate.ticket_email_summary(sent_count, emails) })
  end

  # "Name (#id) was sent N emails — M carried their ticket link (slug):" then one line per carrying email.
  def ticket_email_summary(sent_count, emails, outcome: nil)
    total = h.link_to(h.pluralize(sent_count, "email"), h.comments_and_communications_path(person_id: registrant_id),
      target: "_blank", rel: "noopener", class: "font-semibold underline")
    carried = if emails.empty?
      " — none carried their ticket link (#{slug})."
    else
      h.safe_join([ " — ", ticket_emails_link(emails.size), " carried their ticket link (#{slug}):", self.class.ticket_email_list(emails) ])
    end
    summary = h.safe_join([ "#{registrant_label} was sent ", total, carried ])
    outcome ? h.merge_note_item(outcome, summary) : summary
  end

  # One line per email — delivery date then linked subject — so the admin can see which emails carried which link.
  def self.ticket_email_list(emails)
    h.merge_note_list(emails.map { |email|
      subject = email.email_subject.presence || email.kind.to_s.humanize
      h.safe_join([
        "#{email.delivered_at.strftime("%b %-d, %Y")} · ",
        h.link_to(subject, h.notification_path(email), target: "_blank", rel: "noopener", class: "underline")
      ])
    }, "list-[square]")
  end

  # The registrant's name with their person id, so two same-named people in a merge preview stay distinguishable.
  def registrant_label
    return unless registrant

    "#{registrant.full_name} (##{registrant.id})"
  end

  def ticket_emails_link(count)
    h.link_to(h.pluralize(count, "email"), h.notifications_path(query: object.slug),
      target: "_blank", rel: "noopener", class: "font-semibold underline")
  end

  # What linking an organization from this registration's editor does, mirroring
  # EventRegistrationsController#link_and_report. `position` is the title the
  # registrant submitted (the editor's primary submitted entry).
  def link_organization_effects(position:)
    OrganizationServices::LinkSubmittedOrganization.effects(
      record_noun: "registration", person: object.registrant,
      scenario: object.event.linking_scenario, position: position, training_registration: object,
      awaiting_attendance: object.event.facilitator_training? && !object.attended?
    )
  end

  # The CE lifecycle badge, shared by every surface that shows CE status (the
  # registrants index, the CE callout, the CE card on the registration edit page).
  # One progression: Requested → Needs license # → $X due → Approved → Issued, with an
  # admin's denial overriding all but Issued. Approved is blue, Issued is green, Denied
  # is red, every actionable/in-progress state is amber.
  CeBadge = Struct.new(:label, :icon, :classes, keyword_init: true)

  CE_BADGE_CLASSES = {
    green: "bg-green-50 text-green-700 border-green-200",
    blue: "bg-blue-50 text-blue-700 border-blue-200",
    amber: "bg-amber-50 text-amber-700 border-amber-200",
    red: "bg-red-50 text-red-700 border-red-200"
  }.freeze

  # Payment-method indicators in the Payment method column, rendered as colored text
  # (icon + short label, like the "Intends to pay" note) rather than a chip. The first
  # three are keyed by the stored expected_payment_method string (FormBuilderService
  # payment options); Buddy is the separate someone_else_will_pay boolean (buddy
  # system), shown in addition to the method — a registrant can have both. `classes`
  # is the text color.
  PaymentMethodBadge = Struct.new(:short_label, :label, :icon, :classes, keyword_init: true)

  PAYMENT_METHOD_BADGES = {
    FormBuilderService::PAYMENT_METHOD_PAY_NOW =>
      PaymentMethodBadge.new(short_label: "Card", label: "Credit card", icon: "fa-solid fa-credit-card", classes: "text-green-600"),
    "Credit card (later)" =>
      PaymentMethodBadge.new(short_label: "Card later", label: "Credit card (later)", icon: "fa-regular fa-credit-card", classes: "text-amber-600"),
    "Check" =>
      PaymentMethodBadge.new(short_label: "Check", label: "Check", icon: "fa-solid fa-money-check-dollar", classes: "text-sky-600")
  }.freeze

  # Buddy system — someone else covers the cost (the someone_else_will_pay boolean).
  BUDDY_PAYMENT_BADGE = PaymentMethodBadge.new(
    short_label: "Buddy", label: "Someone else will pay", icon: "fa-solid fa-user-group",
    classes: "text-purple-600"
  )

  Badge = Struct.new(:label, :icon, :classes, keyword_init: true)

  # Warning pill when more is allocated than the registration costs — an overpayment
  # an admin needs to reconcile (a merge combining two paid records, a payment left on a
  # now-free event) — nil otherwise. Mirrors the CE decorator's badge so both surfaces
  # signal an overpayment the same way.
  def overpayment_badge
    return unless over_allocated?

    Badge.new(label: "Check payments", icon: "fa-solid fa-triangle-exclamation", classes: "bg-amber-50 text-amber-700 border-amber-200")
  end

  # Total, paid, scholarship, and discounted CSV cells, blank when zero. Each transfer stop's own money is
  # booked at its event like the reports, so it shows once; the other stops' money gets its own cells.
  def own_money_csv_cells
    csv_money_sources.map { |source| csv_cents(own_allocations_sum(source&.polymorphic_name)) }
  end

  def other_transfer_money_csv_cells
    csv_money_sources.map { |source| csv_cents(other_transfer_allocations_sum(source&.polymorphic_name)) }
  end

  def other_transfer_ce_paid_csv_cell = csv_cents(other_transfer_ce_paid_cents)

  # Nil when CE isn't in play (so the index can show a "Create" affordance instead).
  # `simulate_paid:` lets the CE callout's ?admin=true preview the post-payment state
  # without recording a payment. `for_registrant:` words a denial more gently for the
  # registrant ("Not approved") than for staff ("Denied").
  def ce_status_badge(simulate_paid: false, for_registrant: false)
    return unless ce_registered?
    return ce_badge("Issued", "fa-solid fa-circle-check", :green) if ce_certificate_issued?
    return ce_badge(for_registrant ? "Not approved" : "Denied", "fa-solid fa-ban", :red) if ce_denied?
    return ce_badge("Needs license #", "fa-solid fa-id-card", :amber) unless ce_license_provided?
    return ce_badge("#{h.dollars_from_cents(ce_amount_due_cents)} due", "fa-solid fa-dollar-sign", :amber) unless ce_paid_in_full? || simulate_paid

    ce_badge("Approved", "fa-solid fa-thumbs-up", :blue)
  end

  # Priority for sorting the CE column: most-complete first, "Create" (no CE) last.
  # Mirrors the ce_status_badge guard order so the two never drift.
  def ce_status_sort_key
    return 5 unless ce_registered?
    return 0 if ce_certificate_issued?
    return 4 if ce_denied?
    return 3 unless ce_license_provided?
    return 2 unless ce_paid_in_full?
    1
  end

  # Payment-method badges for the roster: the expected payment method (if recorded)
  # plus a Buddy badge when someone else will pay. Either, both, or
  # neither. Unknown/custom method values fall back to a neutral badge so nothing is
  # silently hidden.
  def payment_badges
    badges = []
    if (value = expected_payment_method.presence)
      badges << (PAYMENT_METHOD_BADGES[value] || PaymentMethodBadge.new(
        short_label: value.truncate(12),
        label: value,
        icon: "fa-solid fa-money-bill",
        classes: "text-gray-600"
      ))
    end
    badges << BUDDY_PAYMENT_BADGE if someone_else_will_pay?
    badges
  end

  # Fixed option list ([label, value]) for the roster's Payment method filter, shown
  # on every paid event so the filter is always discoverable (mirroring the Payment
  # status filter). Values are the stored expected_payment_method strings, plus the
  # buddy-system sentinel.
  def self.payment_method_filter_choices
    PAYMENT_METHOD_BADGES.map { |value, badge| [ badge.label, value ] } +
      [ [ BUDDY_PAYMENT_BADGE.label, EventRegistration::BUDDY_PAYMENT_FILTER ] ]
  end

  # Attendance-status pill styling — the single source of truth shared by the
  # editable badge on the registrants table and the read-only pill on the roster.
  ATTENDANCE_STATUS_CLASSES = {
    "registered" => "bg-blue-50 text-blue-700 border-blue-200",
    "attended" => "bg-green-50 text-green-700 border-green-200",
    "incomplete_attendance" => "bg-amber-50 text-amber-700 border-amber-200",
    "cancelled" => "bg-gray-50 text-gray-500 border-gray-200",
    "no_show" => "bg-red-50 text-red-700 border-red-200",
    "transferred_in" => "bg-teal-50 text-teal-700 border-teal-200",
    "transferred_out" => "bg-purple-50 text-purple-700 border-purple-200"
  }.freeze

  ATTENDANCE_STATUS_ICONS = {
    "registered" => "fa-clipboard-list",
    "attended" => "fa-circle-check",
    "incomplete_attendance" => "fa-clock",
    "cancelled" => "fa-ban",
    "no_show" => "fa-circle-xmark",
    "transferred_in" => "fa-right-to-bracket",
    "transferred_out" => "fa-right-from-bracket"
  }.freeze

  def attendance_status_classes
    ATTENDANCE_STATUS_CLASSES.fetch(status, "bg-gray-50 text-gray-500 border-gray-200")
  end

  def attendance_status_icon
    ATTENDANCE_STATUS_ICONS.fetch(status, "fa-question")
  end

  # Pill for how many of an organization's registrations for one event have an
  # outcome.
  def self.status_count_badge(status, count)
    label = EventRegistration::ATTENDANCE_STATUS_LABELS.fetch(status, status.humanize)
    { label: "#{count} #{label.downcase}", icon: ATTENDANCE_STATUS_ICONS.fetch(status, "fa-question"),
      classes: ATTENDANCE_STATUS_CLASSES.fetch(status, "bg-gray-50 text-gray-500 border-gray-200") }
  end

  # Pill bundle for the profile event card's status marker, reusing the shared
  # status SSOT so label, icon, and colors stay in one place.
  def attendance_status_badge
    { label: attendance_status_label, icon: attendance_status_icon, classes: attendance_status_classes,
      outcome: pre_transfer_outcome }
  end

  # Select options for correcting the status held before a transfer out. A saved status
  # outside the usual choices (e.g. attended) is listed, disabled, so the field shows it.
  def status_before_transfer_options
    labels = EventRegistration::STATUS_BEFORE_TRANSFER_LABELS
    selected = status_before_transfer.presence || "registered"
    options = labels.invert.to_a
    options.unshift([ EventRegistration::ATTENDANCE_STATUS_LABELS.fetch(selected, selected.humanize), selected ]) unless labels.key?(selected)
    h.options_for_select(options, selected: selected, disabled: labels.key?(selected) ? nil : selected)
  end

  PRE_TRANSFER_OUTCOME_CLASSES = {
    "cancelled" => "text-gray-500",
    "no_show" => "text-red-600",
    "incomplete_attendance" => "text-amber-600"
  }.freeze

  def pre_transfer_outcome
    return unless pre_transfer_outcome_label

    { label: pre_transfer_outcome_label, classes: PRE_TRANSFER_OUTCOME_CLASSES[status_before_transfer] }
  end

  def title
    name
  end

  # Option label for the affiliation editor's linked-registration picker: event
  # date + title with the registration's linked org(s). Omits the registrant,
  # which is already the affiliation's person.
  # The affiliations index's event picker: event id, then its abbreviation or title.
  def affiliation_event_label
    return "Registration ##{object.id}" unless event

    "##{event.id} · #{event.decorate.compact_label}"
  end

  def affiliation_choice_label
    date = event&.start_date&.strftime("%Y-%m-%d")
    orgs = organizations.map(&:name).join(", ").presence
    [ date, event&.title.presence || "Untitled event", orgs && "— #{orgs}" ].compact.join(" ")
  end

  def detail(length: nil)
  end

  def link_target
    h.registration_ticket_path(slug)
  end

  # Human-readable explanation of why the Delete button is unavailable, or nil
  # when the registration is deletable. Reverted payments still leave allocation
  # rows, so they count here even though they net to zero — hence the aside.
  def deletion_blocked_reason
    return if deletable?

    reasons = []
    reasons << "financial records — payments, scholarships, discounts, or refunds (reverted payments still count)" if allocations.exists?
    reasons << "a CE registration with payment records" if ce_allocations?
    reasons << "an attendance outcome on record (attended, partial, or no-show)" if attendance_recorded?
    reasons << "a transfer to another event" if transferred_out?
    "Can't be deleted — this registration has #{reasons.to_sentence}."
  end

  def default_display_image
    return event.primary_asset.file if event.respond_to?(:primary_asset) && event.primary_asset&.file&.attached?
    "theme_default.png"
  end

  private

  def ce_badge(label, icon, color)
    CeBadge.new(label: label, icon: icon, classes: CE_BADGE_CLASSES.fetch(color))
  end

  def csv_money_sources = [ nil, Payment, Scholarship, Discount ]

  def csv_cents(cents)
    cents.positive? ? h.dollars_from_cents(cents) : ""
  end
end
