module EventRegistrationsHelper
  # The registrations index's Event type options, plus — when a report drilled in
  # with a mix of Event::KINDS (e.g. "live,other") — that mix as its own option, so
  # the select shows the filter actually applied.
  def event_type_filter_options(selected)
    options = EventRegistration::EVENT_TYPE_FILTER_OPTIONS
    kinds = selected.to_s.split(",") & Event::KINDS
    return options if kinds.size < 2

    options + [ [ kinds.map { |kind| Event::KIND_LABELS[kind] }.join(" + "), selected ] ]
  end

  LOCKED_SECTION_NOTE = "These are no longer editable for transferred out registrations.".freeze

  def account_access_title(registration, memberships: [])
    event = registration.event
    return "Portal access" unless event.facilitator_training?

    title = "Portal access complete"
    title += " — welcome sent #{l(registration.welcome_sent_at, format: :long)}" if registration.welcome_sent_at.present?

    membership = memberships.find { |m| m.start_date <= Date.current && m.end_date >= Date.current } ||
                 memberships.max_by(&:end_date)
    title += "; membership started" if !event.on_demand? && membership
    title
  end

  # Wraps a locked edit-form section in a disabled <fieldset> so its inputs can't be
  # changed or submitted, dimming it as a visual cue. Out-links (Edit scholarship,
  # View allocations…) stay clickable — a <fieldset disabled> only disables form
  # controls, not anchors — so an admin can still reach those flows (with a warning
  # on arrival). When not locked, yields the content untouched. (issue #1944)
  # wrapper_class places a locked section in a parent grid, e.g. its column span.
  def locked_fieldset(locked, wrapper_class: nil, &block)
    content = capture(&block)
    return content unless locked

    # Grid keeps cards in a row equal height; the lock sits outside the fieldset to stay undimmed.
    fieldset = content_tag(:fieldset, content, disabled: true, class: "grid min-w-0 grid-cols-1 space-y-6 border-0 p-0 opacity-60")
    lock = content_tag(:span, tag.i(class: "fa-solid fa-lock"),
                       title: LOCKED_SECTION_NOTE, role: "img", aria: { label: LOCKED_SECTION_NOTE },
                       class: "absolute -right-2 -top-2 flex h-6 w-6 cursor-help items-center justify-center rounded-full border border-purple-200 bg-purple-50 text-xs text-purple-600")
    content_tag(:div, fieldset + lock, class: [ "relative grid", wrapper_class ])
  end
end
