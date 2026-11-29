module EventHelper
  # The admin-only sample-ticket preview path for a behavioral built-in callout's
  # per-registration page, keyed off its builtin_key. Returns nil for a callout
  # with no previewable page, so the sample ticket leaves that card non-navigating.
  def sample_callout_path(event, callout)
    case callout.builtin_key
    when "payment" then sample_payment_event_path(event)
    when "certificate" then sample_certificate_event_path(event)
    when "scholarship" then sample_scholarship_event_path(event)
    when "ce_hours" then sample_ce_event_path(event)
    when "videoconference" then sample_videoconference_event_path(event)
    when "staff" then sample_staff_event_path(event)
    end
  end

  # The "please specify" placeholder for an option label, or nil when the option
  # does not reveal a free-text box. Canonical config lives on FormField (shared
  # with answer validation).
  def specify_placeholder(label)
    FormField.specify_placeholder_for(label)
  end

  # True when a stored answer selects the given specify option: the bare label,
  # or its "<label>: <text>" form. Works for single (string) and multi (array)
  # answers.
  def specify_option_selected?(label, value)
    Array(value).any? { |v| v.to_s == label.to_s || v.to_s.start_with?("#{label}:") }
  end

  # Extracts the user's typed text from a stored "<label>: <text>" answer for the
  # given specify option, or "" when the option is bare or unselected.
  def specify_option_text(label, value)
    answer = Array(value).find { |v| v.to_s == label.to_s || v.to_s.start_with?("#{label}:") }
    answer.to_s.delete_prefix(label.to_s).delete_prefix(":").strip
  end

  # Splits an ActionText rich text into two HTML-safe fragments by character length.
  # Splits at the nearest block-element boundary after `split_length` plain-text characters.
  # Returns [top_html, bottom_html].
  def split_rich_text(rich_text, split_length: 400)
    return [ "".html_safe, "".html_safe ] if rich_text.blank?

    # Access the raw body HTML (no ActionText layout wrappers)
    html = rich_text.body&.to_html.to_s
    return [ "".html_safe, "".html_safe ] if html.blank?

    doc = Nokogiri::HTML.fragment(html)
    children = doc.element_children

    # If no block elements (plain text content), return everything as top
    return [ html.html_safe, "".html_safe ] if children.empty?

    char_count = 0
    split_index = children.length # default: everything in top

    children.each_with_index do |node, i|
      char_count += node.text.length
      if char_count >= split_length
        split_index = i + 1
        break
      end
    end

    top_nodes = children.first(split_index)
    bottom_nodes = children.drop(split_index)

    top_html = top_nodes.map(&:to_html).join.html_safe
    bottom_html = bottom_nodes.map(&:to_html).join.html_safe

    [ top_html, bottom_html ]
  end

  # Back link for any page reached from a bulk payment tray (the expanded card on
  # the bulk payments index). Returns to that index re-expanding the originating
  # submission's row and anchor-scrolling to it. Relies on the originating link
  # passing `expand: submission.id`; the card reads `params[:expand]` to expand and
  # carries a matching `id="payment-card-<id>"` + `scroll-mt-*` for the anchor.
  def bulk_payments_return_path(event)
    expand = params[:expand].presence
    bulk_payments_event_path(
      event,
      expand: expand,
      anchor: ("payment-card-#{expand}" if expand)
    )
  end

  # Registrants-roster filters the bulk-emails (reminder) recipient picker also
  # understands, pulled from the current request so "Send bulk emails" carries
  # the roster's active filters straight into the picker (pre-checking the
  # matching recipients). Roster-only filters (keyword, funder, sector, readiness,
  # status) have no reminder equivalent, so they're dropped.
  def reminder_recipient_filters
    ReminderRecipientFilter::SHARED_ROSTER_KEYS.each_with_object({}) do |key, forwarded|
      forwarded[key] = params[key] if params[key].present?
    end
  end

  def event_show_button(event, truncate_at: nil, subtitle: nil, data: {}, path: nil, compact: false, icon: "fa-calendar-days", stacked: false)
    bg = DomainTheme.bg_class_for(:events, intensity: 50)
    hover_bg = DomainTheme.bg_class_for(:events, intensity: 50, hover: true)
    text = DomainTheme.text_class_for(:events)
    border = DomainTheme.border_class_for(:events)

    padding = compact ? "px-2 py-1" : "px-4 py-2"
    name_size = compact ? "text-xs" : "text-sm"
    icon_size = compact ? "text-sm" : "text-lg"

    link_to path || event_path(event),
            data: data,
            class: "group relative flex items-center gap-2
                    w-full #{padding}
                    border #{border} #{bg} #{hover_bg} rounded-lg
                    transition-colors duration-200
                    font-medium shadow-sm leading-none
                    overflow-hidden" do
      event = event.decorate if event.respond_to?(:decorate)

      icon_tag = content_tag(:i, "", class: "fa-solid #{icon} shrink-0 #{icon_size} #{DomainTheme.text_class_for(:events)}")

      display_name = truncate_at ? truncate(event.name.to_s, length: truncate_at) : event.name.to_s

      name = content_tag(:span, display_name, title: event.name.to_s, class: "font-semibold #{name_size} #{text} truncate")

      if stacked
        date_line = content_tag(:span, subtitle, class: "truncate text-xs text-gray-500 font-normal") if subtitle.present?
        next icon_tag + content_tag(:div, safe_join([ name, date_line ].compact), class: "flex flex-col leading-tight text-left min-w-0")
      end

      # Title and date on one line, separated by a dot; the title truncates while
      # the date stays whole.
      parts = [ name ]
      if subtitle.present?
        parts << content_tag(:span, "·", class: "shrink-0 text-gray-400")
        parts << content_tag(:span, subtitle, class: "shrink-0 #{name_size} text-gray-500 font-normal whitespace-nowrap")
      end

      text_block = content_tag(:div, safe_join(parts), class: "flex items-baseline gap-1.5 leading-none text-left min-w-0")

      icon_tag + text_block
    end
  end

  # The question label to show next to a stored answer: the wording captured at
  # submission time (so editing a question later doesn't rewrite history), falling
  # back to the field's current name when there's no answer on file — e.g. a
  # question added after this person submitted.
  def display_question_label(field, response)
    response&.question_name_when_answered.presence || field&.name
  end

  # [label, answer] rows to show for a field — one per linked resource when it fans out.
  def display_answer_rows(submission, field, response)
    return [ [ display_question_label(field, response), response ] ] unless field.per_resource?

    submission.per_resource_answers(field).map do |resource, answer|
      [ answer&.question_name_when_answered.presence || field.per_resource_question(resource), answer ]
    end
  end

  def display_response_text(field, response)
    text = resolve_answer_text(field, response&.submitted_answer)
    return tag.span("—", class: "text-gray-400") if text.blank?
    text
  end

  # Resolve a stored answer to readable text, mapping the sector/category ids
  # behind the professional fields to their names. Free-text tokens (e.g. an
  # "Other: <text>" answer) aren't ids, so they pass through unchanged. Returns
  # nil for a blank answer (unlike display_response_text, which renders a
  # placeholder), so it suits inline header values on the scholarship page.
  def resolve_answer_text(field, submitted_answer)
    return if submitted_answer.blank?

    tokens = submitted_answer.split(", ")
    resolve = ->(klass) {
      tokens.filter_map { |token| klass.find_by(id: token)&.name || (token unless token.match?(/\A\d+\z/)) }
            .join(", ").presence || submitted_answer
    }
    case field&.field_identifier
    when *FormField::SECTOR_FIELD_IDENTIFIERS
      resolve.call(Sector)
    when *FormField::AGE_GROUP_FIELD_IDENTIFIERS
      resolve.call(Category)
    else
      submitted_answer
    end
  end
end
