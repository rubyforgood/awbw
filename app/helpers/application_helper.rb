module ApplicationHelper
  # Single source of truth for the muted gray on page eyebrows / back-nav links.
  # Callers keep their own size/padding; interpolate this for the color.
  def eyebrow_link_class
    "text-gray-500 hover:text-gray-700"
  end

  # Reach this through person_snapshot_link / organization_snapshot_link, which check the policy.
  # TODO: drop `turbo: true` once the event registration edit page is refactored
  # away from one full-page form into sections with their own live updates.
  def snapshot_link(path, name:, link_class: nil, data: {}, compact: false)
    size = compact ? "h-5 w-5" : "h-7 w-7"
    icon_size = compact ? "text-2xs" : "text-sm"

    link_to path,
            data: { turbo: true, turbo_stream: true }.merge(data),
            title: "Snapshot",
            aria: { label: "Snapshot for #{name}" },
            class: "inline-flex #{size} items-center justify-center rounded-full bg-blue-100 text-blue-700 transition-colors duration-200 hover:bg-blue-200 hover:text-blue-800 #{link_class}".strip do
      tag.i(class: "fa-solid fa-window-restore #{icon_size}")
    end
  end

  # Hover-bubble tones (house-style.md "Hover tooltips"): :admin_only for an admin-only
  # bubble on a page non-admins see; :warning when acting on the hint could go badly.
  TOOLTIP_TONES = {
    default: "bg-white text-gray-700 ring-gray-200",
    admin_only: "admin-only bg-blue-100 text-gray-700 ring-blue-200",
    warning: "bg-red-600 font-medium text-white ring-red-700"
  }.freeze

  # Shared hover-bubble look; callers add position, width, padding, and the hover toggle.
  def tooltip_class(tone = :default)
    "rounded-lg text-xs shadow-lg ring-1 #{TOOLTIP_TONES.fetch(tone)}"
  end

  # Hidden inputs carrying a params hash through a GET form, preserving array
  # values as `key[]` so multi-value filters survive the round-trip (a plain
  # hidden_field_tag would stringify the whole array into one broken value).
  def hidden_filter_fields(params_hash)
    safe_join(params_hash.flat_map do |key, value|
      if value.is_a?(Array)
        value.map { |item| hidden_field_tag("#{key}[]", item, id: nil) }
      else
        hidden_field_tag(key, value, id: nil)
      end
    end)
  end

  # Byline for an AuthorCreditable record. Links each credited author to their person
  # profile when the viewer can open it; anyone else, and the participant stand-in
  # (Setting.participant_credit_person_id), renders as plain text. The
  # names and the separator come from the record (`credited_name_for_person`,
  # `CREDIT_SEPARATOR`), so this matches the plain-text credit everywhere else. Falls
  # back to the plain author_credit label when the credit resolves to nobody linkable
  # (anonymous, legacy free-text, or unattributed), so those never link to a profile.
  def credited_author_link(record, **link_options)
    people = record.credited_author_people
    return record.author_credit if people.empty?

    safe_join(people.map { |person|
      name = record.credited_name_for_person(person)
      linkable = allowed_to?(:show?, person) && !person.participant_credit?
      linkable ? link_to(name, person_path(person), **link_options) : name
    }, AuthorCreditable::CREDIT_SEPARATOR)
  end

  # The credited author as an admin edit-person card, for the workshop log /
  # workshop monthly report / variation idea show pages where an admin wants to jump
  # straight to editing the person. Falls back to the plain byline (a profile
  # link for anyone else, including an owner who can edit their own profile), and
  # honors the credit preference: an anonymous credit has no person, so it stays
  # plain text. Gated on manage? (admin-only) rather than edit?, which an owner
  # now also passes.
  def credited_author_edit_button(record)
    person = record.author_credit_person
    return credited_author_link(record) unless person && allowed_to?(:manage?, person) && !person.participant_credit?

    person_edit_button(person,
                       display_name: record.author_credit,
                       compact: true,
                       width_class: "inline-flex w-fit")
  end

  # The person an author picker should show. Only the record's own author counts —
  # falling back to the creator would present a person nobody chose as the selected
  # author, and saving the form would silently promote them over a legacy credit.
  # New records still default to the current user, which is the documented behavior.
  def author_picker_person(record)
    record.author || (record.new_record? ? current_user&.person : nil)
  end

  # Tags an admin may use in a form field name / group header that should
  # render (rather than escape) on the public form. Block + inline formatting,
  # links, line breaks, and font sizing/coloring (via <font> or inline style).
  # Anything outside this allowlist is stripped by `sanitize`.
  FORM_LABEL_TAGS = %w[br a p span strong b em i u h1 h2 h3 h4 h5 h6 ul ol li font details summary].freeze
  FORM_LABEL_ATTRIBUTES = %w[href target rel style size color face open].freeze

  # Phrasing-only subset for a field/section *name*, which renders inside a
  # <label>, <legend>, heading, <span>, or <strong> — elements whose content
  # model forbids block tags. A <ul>/<ol>/<p>/<h*> there is invalid HTML and the
  # browser hoists it out, breaking the layout, so those are dropped here; inline
  # formatting, links, and font styling stay.
  FORM_LABEL_INLINE_TAGS = %w[br a span strong b em i u font].freeze

  # Tint a section-header icon (the rounded square in a card header) with its
  # domain theme colour only when that section actually holds data, falling back
  # to a muted grey otherwise. Lets the registration edit cards signal at a glance
  # which sections are populated — purely server-rendered, no JS. Pass the domain
  # key (see DomainTheme::COLORS) and a boolean for whether the section has data.
  def section_icon_class(domain, active)
    return "bg-gray-100 text-gray-400" unless active

    "#{DomainTheme.bg_class_for(domain, intensity: 100)} #{DomainTheme.text_class_for(domain, intensity: 600)}"
  end

  # Shared pill/badge recipe. Pass the theme bg/text/border classes; padding varies
  # (static pills use px-2.5, link pills px-5), so it's a param. Pairs with the
  # shared/_badge partial.
  def badge_classes(theme_classes, padding: "px-2 py-0.5")
    "inline-flex items-center gap-1.5 whitespace-nowrap rounded-full border text-xs font-medium #{theme_classes} #{padding}"
  end

  # Render a form field name / header with a safe subset of HTML allowed.
  # Uses Rails' SafeListSanitizer, which strips dangerous URL schemes
  # (e.g. javascript:) from href and CSS-scrubs the style attribute (dropping
  # unsafe properties/values), so admin-authored markup can't inject XSS.
  def form_label_html(text)
    sanitize(text.to_s, tags: FORM_LABEL_TAGS, attributes: FORM_LABEL_ATTRIBUTES)
  end

  # Like form_label_html but for a name rendered in a phrasing-only context (a
  # <label>, <legend>, heading, <span>, or <strong>) where block tags are invalid.
  def form_label_inline_html(text)
    sanitize(text.to_s, tags: FORM_LABEL_INLINE_TAGS, attributes: FORM_LABEL_ATTRIBUTES)
  end

  # Render an admin-authored custom message included in a reminder email with the
  # same safe subset of HTML as form labels (bold, italics, links, lists, line
  # breaks). Reuses form_label_html so the allowlist — and its XSS scrubbing —
  # stays in one place. Available to mailer views via `helper ApplicationHelper`.
  def reminder_message_html(text)
    form_label_html(text)
  end

  # Plain text for a text email: tags become line breaks, HTML codes become characters.
  def plain_text_from_html(html)
    Loofah.fragment(html.to_s).to_text(encode_special_chars: false).tr("\u00a0", " ").strip
  end

  # The day-relative phrase appended to the default reminder message: " today",
  # " tomorrow", " in N days", or "" when the day count isn't known. Leads with a
  # space so it can be concatenated directly after "...event". The day count is
  # wrapped in <strong> (the message field renders sanitized HTML), so it lands
  # bold in the email.
  def reminder_days_phrase(days_until_event)
    return "" unless days_until_event.is_a?(Integer)
    case days_until_event
    when 0 then " <strong>today</strong>"
    when 1 then " <strong>tomorrow</strong>"
    else " in <strong>#{days_until_event} days</strong>"
    end
  end

  # Default text pre-filled into the editable reminder message on the bulk
  # reminder page (admins can edit or clear it). The day count is resolved when
  # the page renders — it's event-level, so the same for every recipient.
  # Self-paced training gets its own copy: there's no meaningful day count, and
  # its details box is hidden by default, so "the following event" would dangle
  # with nothing under it. Naming the title inline keeps the email identifiable.
  # Just "training", not "on-demand training" — these titles already say so
  # ("On-Demand Training 2026"), and the pairing reads as a stutter.
  def default_reminder_message(days_until_event, event: nil)
    organization = app_organization_name
    opening = if event&.on_demand?
      "This is a reminder that you're registered for the #{organization} training <strong>#{ERB::Util.html_escape(event.title)}</strong>."
    else
      "This is a reminder that you're registered for the following #{organization} event#{reminder_days_phrase(days_until_event)}."
    end
    # Any event with a deadline states it here, in copy the admin can reword — the
    # email template has no standalone deadline block, so this is the only place
    # it appears and it can't land twice.
    deadline = event&.decorate&.completion_deadline_display
    [ opening, ("Please complete it by <strong>#{deadline}</strong>." if deadline) ].compact.join(" ")
  end

  # Default subject line pre-filled into the editable subject field on the bulk
  # reminder page (admins can edit it). Mirrors the mailer's fallback subject; the
  # event date is event-level, resolved here in the app default time zone.
  def default_reminder_subject(event)
    event.decorate.default_reminder_subject
  end

  # Tokens an admin can drop into a form header; each is filled from the event the
  # form is rendered for (see form_header_html). A standalone registration form is
  # shared across events, so the header can't hard-code event specifics. Each entry:
  # [label, example] — surfaced as a reference on the form editor. Keep the keys in
  # sync with the substitutions in form_header_html.
  FORM_HEADER_TOKENS = {
    "{{event_title}}" => [ "Event title", "AWBW Facilitator Training" ],
    "{{event_dates}}" => [ "Event date(s)", "July 23-24, 2026" ],
    "{{event_times}}" => [ "Event start-end time", "9 am - 4:30 pm PST" ],
    "{{event_fee}}" => [ "Registration fee", "$1,500" ],
    "{{event_platform}}" => [ "Virtual platform", "Zoom" ],
    "{{event_location}}" => [ "In-person location", "Los Angeles, CA" ],
    "{{event_month_year}}" => [ "Event month and year", "July 2026" ],
    "{{registration_close}}" => [ "Registration close date", "July 20 at 9am PST" ]
  }.freeze

  # Render a form header, filling event-driven tokens (see FORM_HEADER_TOKENS) from
  # the event the form is being shown for. The public registration pages pass
  # `event:`; the standalone form preview has none, so tokens fall back to a neutral
  # phrase. HTML is sanitized via form_label_html.
  def form_header_html(form, event: nil)
    text = form.header.to_s
      .gsub("{{event_title}}", event&.title.presence || "this event")
      .gsub("{{event_dates}}", event_dates_label(event) || "the event dates")
      .gsub("{{event_times}}", event_times_label(event) || "the scheduled time")
      .gsub("{{event_fee}}", event_fee_label(event) || "the registration fee")
      .gsub("{{event_platform}}", event_platform_label(event) || "online")
      .gsub("{{event_location}}", event_location_label(event) || "the event location")
      .gsub("{{event_month_year}}", event&.start_date&.strftime("%B %Y") || "upcoming")
      .gsub("{{registration_close}}", event_registration_close_label(event) || "soon")
    form_label_html(text)
  end

  # True when the header contains any {{token}} placeholder, so previews (which
  # have no event in scope) can flag that the live values come from the event.
  def form_header_uses_tokens?(form)
    header = form&.header.to_s
    FORM_HEADER_TOKENS.keys.any? { |token| header.include?(token) }
  end

  # Weekday-prefixed date for the registration details panel, without the year
  # (the year lives in the page hero) — e.g. "Wednesday, August 12" or
  # "Thursday-Friday, July 23-24". Nil when the event has no start date.
  def event_dates_detail_label(event)
    return unless event&.start_date
    s = event.start_date.in_time_zone(Time.zone)
    e = (event.end_date || event.start_date).in_time_zone(Time.zone)
    return s.strftime("%A, %B %-d") if s.to_date == e.to_date
    if s.year == e.year && s.month == e.month
      "#{s.strftime("%A")}-#{e.strftime("%A")}, #{s.strftime("%B %-d")}-#{e.strftime("%-d")}"
    else
      "#{s.strftime("%A, %B %-d")} - #{e.strftime("%A, %B %-d")}"
    end
  end

  # Event date or date range as plain text (e.g. "July 23-24, 2026"), mirroring the
  # event show page's date line, or nil when the event has no start date.
  def event_dates_label(event)
    return unless event&.start_date
    s = event.start_date.in_time_zone(Time.zone)
    e = (event.end_date || event.start_date).in_time_zone(Time.zone)
    return s.strftime("%B %-d, %Y") if s.to_date == e.to_date
    if s.year == e.year && s.month == e.month
      "#{s.strftime("%B %-d")}-#{e.strftime("%-d")}, #{s.year}"
    elsif s.year == e.year
      "#{s.strftime("%B %-d")} - #{e.strftime("%B %-d")}, #{s.year}"
    else
      "#{s.strftime("%B %-d, %Y")} - #{e.strftime("%B %-d, %Y")}"
    end
  end

  # Event start-end time as plain text (e.g. "9 am - 4:30 pm PST"), mirroring the
  # event show page's time formatting (minutes hidden when :00), or nil with no start.
  # Days with their own hours list each day ("Thu 9 am - 5 pm, Fri 10 am - 3 pm PST").
  def event_times_label(event)
    return unless event&.start_date
    s = event.start_date.in_time_zone(Time.zone)
    zone = s.strftime("%Z")
    if event.varying_daily_times?
      days = event.event_dates.map do |date|
        "#{date.strftime("%a")} #{clock_range_label(event.daily_start_at(date), event.daily_end_at(date))}"
      end
      return "#{days.join(", ")} #{zone}"
    end
    "#{clock_range_label(s, (event.end_date || event.start_date).in_time_zone(Time.zone))} #{zone}"
  end

  def clock_range_label(starts_at, ends_at)
    format = ->(d) do
      t = d.strftime("%-l")
      t += ":#{d.strftime("%M")}" unless d.strftime("%M") == "00"
      "#{t} #{d.strftime("%P")}"
    end
    return format.call(starts_at) if ends_at.nil? || (starts_at.hour == ends_at.hour && starts_at.min == ends_at.min)
    "#{format.call(starts_at)} - #{format.call(ends_at)}"
  end

  # Registration fee as plain text ("$1,500" or "Free"), or nil when no cost is set.
  def event_fee_label(event, discount_cents: 0)
    return unless event && event.cost_cents.present?
    return dollars_from_cents([ event.cost_cents - discount_cents.to_i, 0 ].max) if discount_cents.to_i.positive?
    event.cost_cents.zero? ? "Free" : dollars_from_cents(event.cost_cents)
  end

  # Virtual platform label (e.g. "Zoom"), only for events with a videoconference
  # link configured; nil otherwise (in-person or unset). Uses the event's own
  # label, falling back to the platform name derived from the link's host when
  # the label is blank.
  def event_platform_label(event)
    return unless event&.videoconference_url.present?
    event.videoconference_label.presence || event.decorate.videoconference_domain
  end

  # In-person location name (e.g. "Los Angeles, CA"), or nil when the event has no
  # physical location set.
  def event_location_label(event)
    event&.location&.name.presence
  end

  # Registration close date for form-header interpolation and the details panel,
  # e.g. "July 20 at 9am PST": plain day (no ordinal), no year, compact time
  # (minutes only when not on the hour). Nil when there's no close date. The
  # date and time parts are split out so the details panel can grey out the time.
  def event_registration_close_label(event)
    return unless event&.registration_close_date
    "#{event_registration_close_date_label(event)} #{event_registration_close_time_label(event)}"
  end

  # Just the day portion of the registration close (e.g. "July 20"), or nil.
  def event_registration_close_date_label(event)
    close = event&.registration_close_date
    return unless close
    close.in_time_zone(Time.zone).strftime("%B %-d")
  end

  # Just the time portion of the registration close, prefixed with "at" and
  # carrying the zone (e.g. "at 9am PST"); minutes hidden on the hour. Nil when
  # there's no close date.
  def event_registration_close_time_label(event)
    close = event&.registration_close_date
    return unless close
    local = close.in_time_zone(Time.zone)
    time = local.strftime("%-l")
    time += ":#{local.strftime("%M")}" unless local.strftime("%M") == "00"
    time += local.strftime("%P")
    "at #{time} #{local.strftime("%Z")}"
  end

  # The accent strip partial for the current page, chosen from its page_bg_class
  # policy marker (set with content_for at the top of the view, so it is captured
  # before the shell renders):
  #   admin-only            → brand-navy admin sweep (internal tool)
  #   any …public…          → public rainbow rule (genuinely public pages)
  #   admin-or-owner…       → half navy / half rainbow (admin OR the record owner)
  #   admin-or-auth…        → the teal rainbow rule (any authenticated user)
  #   otherwise             → public rainbow rule
  def accent_strip_partial
    marker = content_for(:page_bg_class).to_s
    return "shared/admin_accent_strip" if marker.start_with?("admin-only")
    return "shared/brand_accent_strip" if marker.include?("public")
    return "shared/owner_accent_strip" if marker.include?("owner")
    return "shared/brand_accent_strip_alt" if marker.include?("auth")
    "shared/brand_accent_strip"
  end

  # Rainbow gradient accent bar shown beside form section headers.
  def form_section_bar_class
    "h-5 w-1 rounded-full bg-[linear-gradient(to_bottom,#ec4899,#f97316,#22c55e,#3b82f6,#8b5cf6)]"
  end

  # Returns the selectable options for a form field as [ label, value, description ]
  # tuples (description is nil for sectors and present only for categories that have
  # one), or nil when the field has no dynamic source (callers fall back to the
  # field's own stored answer options). Shared by the public form's radio and
  # checkbox rendering so a dynamic field renders the same options regardless
  # of which single/multiple choice type it was set to. The set of valid submission
  # values for these is mirrored by FormField#allowed_answer_values.
  def dynamic_form_field_options(field)
    case field.field_identifier
    when *FormField::SECTOR_FIELD_IDENTIFIERS
      field.sector_options.map { |sector| [ sector.name, sector.id.to_s, sector.description ] }
    when *FormField::DYNAMIC_FIELD_CATEGORY_TYPES.keys
      field.dynamic_categories.map { |category| [ category.name, category.id.to_s, category.description ] }
    end
  end

  # Resolves the signed blob id a file-upload field carries back when its form is
  # re-rendered after a validation error, so the form can show what is already
  # uploaded rather than making the registrant pick the file again. nil when the
  # value is missing or isn't a live signed id.
  def retained_upload_blob(signed_id)
    return if signed_id.blank?

    ActiveStorage::Blob.find_signed(signed_id.to_s)
  end

  # True when a dropdown field carries an "Other" option that the public form
  # strips (dropdowns have no free-text input). Checks the field's effective
  # options — dynamic sources (sectors/categories) as well as author-managed
  # stored options — so the editor and preview warn wherever "Other" would
  # silently disappear.
  def dropdown_hides_other?(field)
    return false unless field.answer_type == "single_select_dropdown"

    options = dynamic_form_field_options(field) ||
      field.form_field_answer_options.includes(:answer_option).map { |ffao| [ ffao.answer_option.name ] }
    options.any? { |label, _| FormField.other_option?(label) }
  end

  # Describes where a dynamic-option field's choices come from, for the form
  # editor badge: a sentence-case label and a link to the filtered admin list
  # that manages those options. Returns nil for fields with stored options.
  def form_field_option_source(field)
    if field.field_identifier.in?(FormField::SECTOR_FIELD_IDENTIFIERS)
      { label: "Sectors", path: sectors_path }
    elsif (type_name = FormField::DYNAMIC_FIELD_CATEGORY_TYPES[field.field_identifier])
      type = CategoryType.find_by(name: type_name)
      return unless type
      { label: "#{type.name.underscore.humanize} categories", path: categories_path(category_type_id: type.id) }
    end
  end

  INDEX_BUTTON_ICONS = {
    community_news:      "fa-newspaper",
    stories:             "fa-book-open",
    story_ideas:         "fa-lightbulb",
    workshop_logs:       "fa-clipboard-list",
    event_registrations: "fa-ticket",
    workshop_monthly_reports:     "fa-file-lines",
    events:              "fa-calendar-days",
    people:              "fa-user",
    organizations:       "fa-building",
    workshops:           "fa-chalkboard-user",
    workshop_variations: "fa-shapes",
    resources:           "fa-book",
    scholarships:        "fa-graduation-cap",
    notifications:       "fa-bell",
    grants:              "fa-hand-holding-dollar",
    form_submissions:    "fa-file-signature",
    payments:            "fa-money-check-dollar",
    profile_change_requests: "fa-user-pen",
    topic_subscriptions: "fa-envelope-open-text",
    memberships:         "fa-id-card",
    continuing_education_registrations: "fa-award",
    workshop_ideas:          "fa-lightbulb",
    workshop_variation_ideas: "fa-lightbulb"
  }.freeze

  # Themed card-style link to a filtered index. The collection drives the
  # model identity (DomainTheme color + default label + default icon + count
  # + default index path). Pass `params:` for filter params, or `path:` to
  # override entirely (e.g. nested routes).
  def index_button(collection, params: {}, path: nil, label: nil, icon: nil, hide_count: false, hide_icon: false, data: {})
    klass = collection.klass
    key = klass.name.underscore.pluralize.to_sym
    label ||= key.to_s.humanize
    icon  ||= INDEX_BUTTON_ICONS[key] || "fa-folder"
    path  ||= send("#{klass.model_name.route_key}_path", params)

    bg       = DomainTheme.bg_class_for(key, intensity: 50)
    hover_bg = DomainTheme.bg_class_for(key, intensity: 50, hover: true)
    text     = DomainTheme.text_class_for(key)
    border   = DomainTheme.border_class_for(key)

    link_to path,
            data: { turbo_prefetch: false }.merge(data),
            class: "group flex items-center gap-3 w-full px-3 py-2 rounded-lg
                    border #{border} #{bg} #{hover_bg}
                    transition-colors duration-200 shadow-sm" do
      icon_tag = if hide_icon
        "".html_safe
      else
        content_tag(:span, class: "#{text} w-5 text-center") do
          content_tag(:i, "", class: "fa-solid #{icon}")
        end
      end

      label_tag = content_tag(:span, label, class: "font-medium #{text} truncate")

      count = collection.count
      count_tag = if hide_count || count.zero?
        "".html_safe
      else
        content_tag(:span,
                    number_with_delimiter(count),
                    class: "ml-auto inline-flex items-center justify-center min-w-[2.25rem] px-2 py-0.5 text-sm font-semibold rounded-full bg-white #{text} border #{border}")
      end

      icon_tag + label_tag + count_tag
    end
  end

  # Best viewable path for a record (e.g. a notification's noticeable), or nil
  # when its model has no route. FormSubmissions have no polymorphic route, so
  # they get a tailored destination via form_submission_link_path.
  def routable_path(record)
    return form_submission_link_path(record) if record.is_a?(FormSubmission)
    # A profile change request has no show route; send viewers to the admin queue.
    return profile_change_requests_path if record.is_a?(ProfileChangeRequest)
    polymorphic_path(record)
  rescue NoMethodError
    nil
  end

  # Where to view a form submission. When the submitter has a public event
  # registration, send the viewer to their registration details page (the public
  # "ticket"/details view, keyed by the registration slug). The event is resolved
  # directly, or indirectly through the form's matching join role for older
  # submissions without a stored event. Otherwise — bulk payments and event-less
  # submissions, which have no registration — fall back to the form submission
  # show page.
  def form_submission_link_path(submission)
    event = submission.resolved_event
    registration = event && submission.person&.event_registrations&.find_by(event: event)
    return event_public_registration_path(event, reg: registration.slug) if registration&.slug.present?
    form_submission_path(submission)
  end

  # A friendly type name for a noticeable record, e.g. "Registration" or "Bulk
  # payment" rather than the raw model name ("EventRegistration").
  def noticeable_type_label(record)
    return "Registration" if record.is_a?(EventRegistration)

    if record.is_a?(FormSubmission)
      return record.role == "bulk_payment" ? "Bulk payment" : "Form submission"
    end

    record.class.name.underscore.humanize
  end

  # A human-friendly name for a noticeable record (the registrant and event for a
  # registration, the submitter and form for a submission, otherwise the record's
  # own title/name), so links read as the thing rather than its model class.
  def noticeable_label(record)
    label = case record
    when EventRegistration
      [ person_name(record.registrant), event_title_with_month_year(record.event) ].compact_blank.join(" · ")
    when FormSubmission
      [ person_name(record.person), record.form&.name ].compact_blank.join(" · ")
    else
      record.try(:title) || record.try(:name) || record.try(:full_name)
    end

    label.presence || "##{record.id}"
  end

  # A pill button for any noticeable record — same shape as the person/event
  # profile buttons (bordered, rounded, themed by the record's domain) but with
  # no avatar or icon: a small type label plus the record's name, linking to it.
  # Falls back to a non-clickable span when the record has no routable path.
  def record_button(record, compact: true)
    key = record.model_name.plural.to_sym
    padding = compact ? "px-2 py-1" : "px-4 py-2"
    name_size = compact ? "text-xs" : "text-sm"

    inner = content_tag(:span, noticeable_type_label(record), class: "shrink-0 text-2xs text-gray-400 uppercase") +
            content_tag(:span, noticeable_label(record), class: "truncate font-semibold #{name_size} #{DomainTheme.text_class_for(key)}")
    body = content_tag(:div, inner, class: "flex min-w-0 items-center gap-1.5 leading-none text-left")

    classes = "group relative flex w-fit max-w-md items-center gap-2 #{padding} " \
              "rounded-lg border #{DomainTheme.border_class_for(key)} #{DomainTheme.bg_class_for(key, intensity: 50)} " \
              "#{DomainTheme.bg_class_for(key, intensity: 50, hover: true)} font-medium shadow-sm leading-none transition-colors duration-200"

    path = routable_path(record)
    return content_tag(:span, body, class: classes, title: noticeable_label(record)) unless path

    link_to path, class: classes, title: noticeable_label(record) do
      body
    end
  end

  # Event title with its month and year appended (e.g. "AWBW Facilitator
  # Training (August 2026)") so a registration reads as which occurrence it's for.
  def event_title_with_month_year(event)
    return if event.blank?

    event.decorate.title_with_month_year
  end

  def search_page(params)
    params[:search] ? params[:search][:page] : 1
  end

  def months_with_year
    (1..12).collect { |m| "#{m}/#{today.year}" }
  end

  def current_month_with_year
    today.strftime("%_m/%Y")
  end

  def current_year
    today.year
  end

  def today
    Date.today
  end

  def display_banner
    # Cache banners to avoid repeated queries during page render
    @banners ||= Banner.active.select("id, content").to_a
    return if @banners.empty?

    safe_content_array = @banners.map { |banner|
      sanitize(
        banner.content,
        tags: %w[a b br],
        attributes: %w[href style]
      )
    }

    safe_content = safe_content_array.join("<br>")

    content_tag(:div, id: "banner-news", class: "bg-yellow-200 text-black text-center px-4 py-2") do
      content_tag(:div, safe_content.html_safe, class: "font-medium")
    end
  end

  def icon_for_mimetype(mime)
    mimes = {
        "image" => "fa-file-image",
        "audio" => "fa-file-audio",
        "video" => "fa-file-video",
        # Documents
        "application/pdf" => "fa-file-pdf",
        "application/msword" => "fa-file-word",
        "application/vnd.ms-word" => "fa-file-word",
        "application/vnd.oasis.opendocument.text" => "fa-file-word",
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document" => "fa-file-word",
        'application/vnd.ms-excel': "fa-file-excel",
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" => "fa-file-excel",
        "application/vnd.oasis.opendocument.spreadsheet" => "fa-file-excel",
        "application/vnd.ms-powerpoint" => "fa-file-powerpoint",
        "application/vnd.openxmlformats-officedocument.presentationml" => "fa-file-powerpoint",
        "application/vnd.oasis.opendocument.presentation" => "fa-file-powerpoint",

        # Archives
        "application/gzip" => "fa-file-archive"
    }

    if mime
      m = mimes[mime.split("/").first]
      m ||= mimes[mime]
    end

    m ||= "fa-file"

    "fas #{m}"
  end

  def display_count(value)
    value.to_i.zero? ? "--" : number_with_delimiter(value)
  end

  # Currency for an amount given in cents, dropping the cents when the amount is
  # a whole number of dollars: 150000 → "$1,500", 75050 → "$750.50".
  def dollars_from_cents(cents, always_cents: false)
    MoneyFormatter.dollars_from_cents(cents, always_cents:)
  end

  # Like dollars_from_cents but preserves a leading minus for negative amounts.
  def signed_dollars_from_cents(cents)
    MoneyFormatter.signed_dollars_from_cents(cents)
  end

  # A plain number without insignificant trailing zeros (e.g. CE hours): 6.0 → "6",
  # 1.5 → "1.5". Nil for a blank input so callers can render their own placeholder.
  def plain_number(number)
    NumberFormatter.plain(number)
  end

  # Timezone hint phrased for whoever the form is about: second person when you're
  # editing your own settings, third person ("User") when an admin edits someone else.
  def timezone_visibility_hint(user)
    subject = allowed_to?(:manage?, user) ? "User" : "You"
    "#{subject} will see times and dates in this timezone."
  end

  def navbar_bg_class
    if staging_environment? && !params[:nav_bg_primary].present?
      "bg-red-600"
    else
      "bg-primary"
    end
  end

  def staging_environment?
    ENV["RAILS_ENV"] == "staging" || Rails.env == "staging"
  end

  def favicon_file
    case Rails.env.to_s
    when "production"
      "logo-circle.png"
    when "staging"
      "favicon.png"
    else
      "theme_default.png"
    end
  end

  def email_confirmation_icon(user)
    if user.unconfirmed_email.present?
      content_tag(:span, "pending confirmation", class: "text-yellow-600 font-medium", title: "Email change pending confirmation")
    elsif user.confirmed_at.present?
      content_tag(:span, "confirmed", class: "text-green-600 font-medium", title: "Email confirmed")
    else
      content_tag(:span, "unconfirmed", class: "text-red-600 font-medium", title: "Email not confirmed")
    end
  end

  def email_label_with_confirmation_icon(user)
    "Email #{email_confirmation_icon(user)}".html_safe
  end

  # Returns checkbox options for the visibility filter dropdown.
  # Each entry is [label, param_name, admin_only].
  # Options adapt to the model's columns and the user's role.
  def visibility_filter_options(model_class, admin:, authenticated:)
    cols = model_class.column_names
    options = []

    if admin
      options << [ "Published", :published, true ]
      options << [ "Unpublished", :unpublished, true ]
      options << [ "Funder-only", :funder_only, true ] if cols.include?("funder_only")
      options << [ "Hidden from search", :hidden_from_search, true ] if cols.include?("hidden_from_search")
      options << [ "Featured", :featured, false ]             if cols.include?("featured")
      options << [ "Publicly visible", :publicly_visible, false ] if cols.include?("publicly_visible")
      options << [ "Publicly featured", :publicly_featured, false ] if cols.include?("publicly_featured")
    elsif authenticated
      options << [ "Not featured", :not_featured, false ]     if cols.include?("featured")
      options << [ "Featured", :featured, false ]             if cols.include?("featured")
      options << [ "Publicly visible", :publicly_visible, false ] if cols.include?("publicly_visible")
      options << [ "Publicly featured", :publicly_featured, false ] if cols.include?("publicly_featured")
    else
      options << [ "Not publicly featured", :not_publicly_featured, false ] if cols.include?("publicly_featured")
      options << [ "Publicly featured", :publicly_featured, false ]         if cols.include?("publicly_featured")
    end

    options
  end

  def applied_visibility_filter_labels(model_class, admin:, authenticated:)
    visibility_filter_options(model_class, admin: admin, authenticated: authenticated)
      .select { |_label, param_name, _admin_only| ActiveModel::Type::Boolean.new.cast(params[param_name].presence) }
      .map(&:first)
  end

  # Mirrors collection#refreshSummaries so the first render matches its live updates.
  def checked_summary_text(checked_labels, empty:, many:)
    return empty if checked_labels.empty?
    return checked_labels.first if checked_labels.one?

    many
  end

  # Fundamental US time zones only (for user preference dropdown).
  # Order: Eastern → Pacific, then Alaska, Hawaii, Arizona.
  # The admin-flagged organization running this app. Memoized so the footer on every
  # page doesn't re-query.
  def app_organization
    @app_organization ||= Setting.app_organization
  end

  def app_organization_name
    Setting.app_organization_name
  end

  def app_organization_website
    Setting.organization_website
  end

  def app_organization_phone
    Setting.organization_phone
  end

  # A dialable href: digits only, with the US country code when that's all there is.
  def tel_href(phone)
    digits = phone.to_s.gsub(/\D/, "")
    digits = "1#{digits}" if digits.length == 10

    "tel:+#{digits}"
  end

  # The organization's address on one line, for a certificate's issuing block.
  def app_organization_address_line
    Setting.organization_address_lines.join(", ")
  end

  def default_organization_for_form(object)
    return object.organization if object.organization.present?

    if allowed_to?(:manage?, object)
      Setting.app_organization
    elsif current_user.person&.affiliations&.count == 1
      current_user.person.primary_organization
    end
  end

  def custom_caret_style
    "background-image:url(\"data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='12' height='12' viewBox='0 0 12 12'%3E%3Cpath fill='%236b7280' d='M2 4l4 4 4-4'/%3E%3C/svg%3E\");background-position:right 0.75rem center;background-size:12px;background-repeat:no-repeat;"
  end

  def select_caret_class(blank:)
    "w-full px-3 py-2 pr-10 border border-gray-300 rounded-lg appearance-none #{"select-placeholder" if blank}"
  end

  def select_caret_onchange
    "if(this.value){this.classList.remove('select-placeholder')}else{this.classList.add('select-placeholder')}"
  end

  def hidden_fields_for_params(hash, prefix = nil)
    return "".html_safe if hash.blank?

    fields = []
    hash.each do |key, value|
      field_name = prefix ? "#{prefix}[#{key}]" : key.to_s
      case value
      when ActionDispatch::Http::UploadedFile
        next
      when Hash
        fields << hidden_fields_for_params(value, field_name)
      when Array
        value.each_with_index do |item, i|
          if item.is_a?(Hash)
            fields << hidden_fields_for_params(item, "#{field_name}[#{i}]")
          else
            fields << tag.input(type: "hidden", name: "#{field_name}[]", value: item)
          end
        end
      else
        next if key.to_s == "id" && value.blank?
        fields << tag.input(type: "hidden", name: field_name, value: value)
      end
    end
    safe_join(fields)
  end

  def us_time_zone_fundamentals
    zone_names = [
      "Eastern Time (US & Canada)",
      "Central Time (US & Canada)",
      "Mountain Time (US & Canada)",
      "Pacific Time (US & Canada)",
      "Alaska",
      "Hawaii",
      "Arizona"
    ]
    ActiveSupport::TimeZone.us_zones.select { |z| zone_names.include?(z.name) }.sort_by { |z| zone_names.index(z.name) }.map { |z| [ z.to_s, z.name ] }
  end
end
