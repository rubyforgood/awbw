class EventDecorator < ApplicationDecorator
  decorates_association :bookmarkable

  LEGACY_CTA_FONT = "font-family: 'Telefon Bold', sans-serif;".freeze
  ENDED_NOTICE_BASE = "inline-flex items-center justify-center gap-3 rounded-xl border-2 px-6 py-3 text-center text-xl font-bold uppercase tracking-wide shadow-sm sm:text-2xl".freeze
  ENDED_NOTICE_ON_LIGHT = "border-brand-rust bg-white text-brand-rust".freeze
  ENDED_NOTICE_ON_DARK = "border-brand-yellow-400 bg-brand-navy-950/40 text-brand-yellow-400".freeze

  def videoconference_domain
    URI.parse(videoconference_url).host&.split(".")&.[](-2)&.capitalize rescue "video call"
  end

  # The meeting room pulled out of the join URL so registrants can dial in
  # manually: the numeric ID for Zoom (".../j/1234567890") or the meeting code
  # for Google Meet ("meet.google.com/abc-defg-hij"). Returns a { label:, value: }
  # hash, or nil when the URL is blank or the platform isn't recognized.
  def videoconference_room
    return if videoconference_url.blank?

    uri = URI.parse(videoconference_url)
    host = uri.host.to_s.downcase

    if host.end_with?("zoom.us")
      id = uri.path[%r{/(?:j|wc/join|wc)/(\d+)}, 1]
      id && { label: "Meeting ID", value: format_zoom_meeting_id(id) }
    elsif host == "meet.google.com"
      code = uri.path.delete_prefix("/").presence
      code && { label: "Meeting code", value: code }
    end
  rescue URI::InvalidURIError
    nil
  end

  def display_image
    return primary_asset.file if primary_asset&.file&.attached?

    # TODO: revisit once rhino editor embeds are confirmed to work as ActionText attachments
    # if (img = header_image)
    #   return img
    # end

    return gallery_assets.first.file if gallery_assets.first&.file&.attached?
    default_display_image
  end

  def date
    start_date.strftime("%B %d, %Y")
  end

  # Month + year alone (e.g. "October 2026"), to disambiguate same-titled events.
  def month_year
    start_date&.strftime("%B %Y")
  end

  # The canonical "which occurrence" label: title with its month and year
  # appended (e.g. "AWBW Facilitator Training (October 2026)"). Falls back to
  # the bare title when the event has no start date — and for on-demand events,
  # whose year-long span makes a start month meaningless (their titles carry
  # the year themselves, e.g. "On-Demand Training 2026").
  def title_with_month_year
    return title if start_date.blank? || on_demand?

    "#{title} (#{month_year})"
  end

  # Tooltip for a compact event label (e.g. "Facilitator Training · October 2026").
  def hover_title
    return title if start_date.blank? || on_demand?

    "#{title} · #{month_year}"
  end

  # Subject pre-filled on the bulk reminder page and used as the send-time
  # fallback, so the preview and the delivered email always agree. An on-demand
  # event's start date bounds enrollment rather than naming a session, so putting
  # it in the subject reads as "be there on August 7".
  def default_reminder_subject(time_zone: Time.zone.name)
    return "AWBW Portal: Reminder: #{title}" if on_demand? || start_date.blank?

    "AWBW Portal: Reminder: #{title} – #{start_date.in_time_zone(time_zone).strftime("%B %-d, %Y")}"
  end

  # Display in the viewer's TZ. Returns nil when no deadline is set.
  def ce_payment_due_deadline_display
    return if ce_payment_due_deadline.blank?
    ce_payment_due_deadline.in_time_zone(Time.zone).strftime("%-l:%M %p %Z on %B %-d, %Y")
  end

  # The date the training must be finished by (e.g. "August 30, 2026"). Nil when
  # unset. Date-only, so no time or zone is applied — unlike the two payment
  # deadlines below.
  def completion_deadline_display
    return if completion_deadline.blank?
    completion_deadline.strftime("%B %-d, %Y")
  end

  # The ticket payment deadline in the viewer's TZ (e.g. "5:00 PM UTC on April 9,
  # 2026"). Nil when unset. Distinct from ce_payment_due_deadline, which is the
  # continuing-education payment deadline.
  def payment_due_deadline_display
    return if payment_due_deadline.blank?
    payment_due_deadline.in_time_zone(Time.zone).strftime("%-l:%M %p %Z on %B %-d, %Y")
  end

  def unpublished_badge
    { label: "Unpublished", icon: "fa-eye-slash", classes: "border-blue-200 bg-blue-100 text-gray-600" }
  end

  def profile_card_title
    h.safe_join([
      title,
      h.tag.br,
      h.tag.span("#{short_date_range} · #{compact_times}", class: "text-xs text-gray-500")
    ])
  end

  # Daily hours with the start's am/pm dropped when the end carries it
  # (e.g. "9–4:30 pm PDT"), for cards too narrow for `times`.
  def compact_times
    s = start_date.in_time_zone(Time.zone)
    e = (end_date || start_date).in_time_zone(Time.zone)
    clock = ->(t) { t.min.zero? ? t.strftime("%-l") : t.strftime("%-l:%M") }
    finish = "#{clock.call(e)} #{e.strftime('%P')}"
    return "#{finish} #{s.strftime('%Z')}" if s.strftime("%H%M") == e.strftime("%H%M")

    start = s.strftime("%H%M") < e.strftime("%H%M") ? clock.call(s) : "#{clock.call(s)} #{s.strftime('%P')}"
    "#{start}–#{finish} #{s.strftime('%Z')}"
  end

  # Weekday-prefixed date range (e.g. "Thu-Fri, Jan 1-2, 2026") that collapses the
  # year — and the month/weekday where possible — so nothing repeats unnecessarily.
  def date_range
    s = start_date.in_time_zone(Time.zone)
    e = (end_date || start_date).in_time_zone(Time.zone)
    return s.strftime("%a, %b %-d, %Y") if s.to_date == e.to_date

    if s.year == e.year && s.month == e.month
      "#{s.strftime('%a')}-#{e.strftime('%a')}, #{s.strftime('%b')} #{s.strftime('%-d')}-#{e.strftime('%-d')}, #{s.strftime('%Y')}"
    elsif s.year == e.year
      "#{s.strftime('%a, %b %-d')} - #{e.strftime('%a, %b %-d')}, #{s.strftime('%Y')}"
    else
      "#{s.strftime('%a, %b %-d, %Y')} - #{e.strftime('%a, %b %-d, %Y')}"
    end
  end

  # Same collapsed range as `date_range` but without the weekday prefix
  # (e.g. "Sep 20-21, 2026") — for tighter contexts where the weekday is noise.
  def short_date_range
    s = start_date.in_time_zone(Time.zone)
    e = (end_date || start_date).in_time_zone(Time.zone)
    return s.strftime("%b %-d, %Y") if s.to_date == e.to_date

    if s.year == e.year && s.month == e.month
      "#{s.strftime('%b')} #{s.strftime('%-d')}-#{e.strftime('%-d')}, #{s.strftime('%Y')}"
    elsif s.year == e.year
      "#{s.strftime('%b %-d')} - #{e.strftime('%b %-d')}, #{s.strftime('%Y')}"
    else
      "#{s.strftime('%b %-d, %Y')} - #{e.strftime('%b %-d, %Y')}"
    end
  end

  def detail(length: nil)
    length ? description&.truncate(length) : description
  end

  # Short reason an event sits in the index archive list rather than the cards
  # grid: unpublished drafts read as "Draft", everything else there has ended.
  def archive_status_label
    published? ? "Ended" : "Draft"
  end

  def page_title_label
    [ compact_label, (short_date_range if start_date) ].compact_blank.join(" · ")
  end

  # Compact event label for tight/tabular or multi-event contexts: the admin-set
  # abbreviation (e.g. "TOS205") when present, otherwise the full title. Pair it
  # with the full title as a tooltip so the abbreviation is never ambiguous.
  def compact_label
    object.abbreviation.presence || object.title
  end

  # Event-chip label for feed rows: the admin-set abbreviation when present,
  # otherwise the title with its start date so different occurrences of the same
  # event stay distinguishable.
  def chip_label
    object.abbreviation.presence || [ object.title, object.start_date&.strftime("%b %-d, %Y") ].compact_blank.join(" · ")
  end

  # `show_videoconference_details` controls whether the join link/ID/passcode are
  # carried into the calendar entry. Callers with a registration pass that
  # registrant's gate (date + paid/intends); the default falls back to the
  # event-level date gate for registration-less contexts. `re_add_url` and
  # `payment_pending` (per registrant) feed the gated re-download note (see below).
  def calendar_links(show_videoconference_details: object.videoconference_details_visible?, re_add_url: nil, payment_pending: false)
    start_time   = object.start_date.utc.strftime("%Y%m%dT%H%M%SZ")
    end_time     = object.end_date.utc.strftime("%Y%m%dT%H%M%SZ")
    title_encoded = ERB::Util.url_encode(object.title)

    # The join URL doubles as the calendar location, so withhold it from there
    # too until the details may be shared — a physical location (if any) takes
    # its place, otherwise the entry is left without a location.
    has_url      = object.videoconference_url.present? && show_videoconference_details
    has_location = object.location.present?
    location_name = has_location ? object.location.name : nil

    # If both: URL in location field, physical location in description
    # If only URL: URL in location field
    # If only location: location in location field
    # Prefer the admin-authored short description; fall back to a flattened
    # version of the rich show-page description when it's blank.
    event_description = object.short_description.presence || object.rhino_description.to_plain_text

    if has_url && has_location
      cal_location = object.videoconference_url
      base_description = "#{location_name}\n\n#{event_description}"
    elsif has_url
      cal_location = object.videoconference_url
      base_description = event_description
    elsif has_location
      cal_location = location_name
      base_description = event_description
    else
      cal_location = nil
      base_description = event_description
    end

    # Carry the join link, meeting ID/code, and passcode into the calendar entry
    # so registrants have everything they need to connect straight from the event
    # — but only once the details may be shared (date + paid/intends).
    vc_details =
      if show_videoconference_details
        videoconference_calendar_details
      elsif object.videoconference_url.present?
        videoconference_calendar_pending_note(re_add_url: re_add_url, payment_pending: payment_pending)
      end
    description = [ vc_details, base_description ].compact_blank.join("\n\n")

    desc_encoded     = ERB::Util.url_encode(description)
    location_encoded = ERB::Util.url_encode(cal_location.to_s)

    google_link =
      "https://calendar.google.com/calendar/render?action=TEMPLATE" \
        "&text=#{title_encoded}&dates=#{start_time}/#{end_time}" \
        "&details=#{desc_encoded}&location=#{location_encoded}"

    apple_link =
      "data:text/calendar;charset=utf8,BEGIN:VCALENDAR\n" \
        "VERSION:2.0\n" \
        "BEGIN:VEVENT\n" \
        "SUMMARY:#{object.title}\n" \
        "DTSTART:#{start_time}\n" \
        "DTEND:#{end_time}\n" \
        "DESCRIPTION:#{description}\n" \
        "#{"LOCATION:#{cal_location}\n" if cal_location}" \
        "END:VEVENT\n" \
        "END:VCALENDAR"

    outlook_link =
      "https://outlook.live.com/owa/?rru=addevent" \
        "&startdt=#{start_time}&enddt=#{end_time}" \
        "&subject=#{title_encoded}&body=#{desc_encoded}&location=#{location_encoded}"

    office365_link =
      "https://outlook.office.com/owa/?rru=addevent" \
        "&startdt=#{start_time}&enddt=#{end_time}" \
        "&subject=#{title_encoded}&body=#{desc_encoded}&location=#{location_encoded}"

    yahoo_link =
      "https://calendar.yahoo.com/?v=60" \
        "&title=#{title_encoded}&st=#{start_time}" \
        "&et=#{end_time}&desc=#{desc_encoded}&in_loc=#{location_encoded}"

    h.safe_join(
      [
        h.link_to("Google", google_link, class: "text-blue-600 hover:underline text-xs", target: "_blank"),
        h.content_tag(:span, "•", class: "text-gray-300"),
        h.link_to("Apple", apple_link, class: "text-blue-600 hover:underline text-xs",
                  target: "_blank",
                  download: "#{object.title.parameterize}.ics"),
        h.content_tag(:span, "•", class: "text-gray-300"),
        h.link_to("Outlook", outlook_link, class: "text-blue-600 hover:underline text-xs", target: "_blank"),
        h.content_tag(:span, "•", class: "text-gray-300"),
        h.link_to("Office 365", office365_link, class: "text-blue-600 hover:underline text-xs", target: "_blank"),
        h.content_tag(:span, "•", class: "text-gray-300"),
        h.link_to("Yahoo", yahoo_link, class: "text-blue-600 hover:underline text-xs", target: "_blank")
      ],
      " "
    )
  end

  # The note left in a gated calendar entry, telling the viewer to re-download from
  # the Portal once the link unlocks. A calendar description can't hold a link, so
  # `re_add_url` is appended as plain text; the _html form links it for the hover.
  def videoconference_calendar_pending_note(re_add_url: nil, payment_pending: false)
    note = "The videoconference join link isn't in this calendar entry yet. " \
      "Re-download it from the Portal #{videoconference_pending_reveal_phrase(payment_pending: payment_pending)} to include it."
    re_add_url.present? ? "#{note}\n#{re_add_url}" : note
  end

  # HTML form of the note for the hover, linking the re-download phrase to `portal_url`.
  def videoconference_calendar_pending_note_html(portal_url, payment_pending: false)
    link = h.link_to("Re-download it from the Portal", portal_url, class: "underline font-medium")
    h.safe_join([
      "The videoconference join link isn't in this calendar entry yet. ",
      link,
      " #{videoconference_pending_reveal_phrase(payment_pending: payment_pending)} to include it."
    ])
  end

  # True when the event spans more than one calendar day in the viewer's time
  # zone. Display-derived (so it agrees with the dates actually shown), which is
  # why it lives here rather than on the model. Drives singular/plural labels and
  # the "both days" notes in the registration details panel.
  def multi_day?
    return false unless start_date && end_date
    start_date.in_time_zone(Time.zone).to_date != end_date.in_time_zone(Time.zone).to_date
  end

  def times(display_day: false, display_date: false, inline: false, styled: false)
    s = start_date.in_time_zone(Time.zone)
    e = (end_date || start_date).in_time_zone(Time.zone)
    tz_abbr = s.strftime("%Z")
    muted = styled ? "text-lg font-normal text-blue-400" : nil

    # helpers
    day  = ->(d) { d.strftime("%a") }
    date = ->(d) { d.strftime("%b %-d") }
    full_day  = ->(d) { d.strftime("%A") }
    full_date = ->(d) { d.strftime("%B %-d") }
    wrap = ->(text, css) { css ? h.content_tag(:span, text, class: css) : text }

    format_time = lambda do |d|
      hour = d.strftime("%-l")
      min  = d.strftime("%M")
      ampm = d.strftime("%P")

      hide_min = (min == "00")

      t = hour
      t += ":#{min}" unless hide_min
      t += " #{ampm}" # <-- SPACE before am/pm
      t
    end

    tz_display = wrap.call(" #{tz_abbr}", muted)

    # --------------------------------------------------
    # STYLED → two-row layout (show page)
    # --------------------------------------------------
    if styled
      styled_tz = h.content_tag(:span, " #{tz_abbr}", class: "text-lg")

      if s.to_date != e.to_date
        # Multi-day: date range on row 1, time range on row 2
        date_line = if s.month == e.month && s.year == e.year
          "#{s.strftime('%B')} #{s.strftime('%-d')}-#{e.strftime('%-d')}, #{s.strftime('%Y')}"
        elsif s.year == e.year
          "#{s.strftime('%B %-d')} - #{e.strftime('%B %-d')}, #{s.strftime('%Y')}"
        else
          "#{s.strftime('%B %-d, %Y')} - #{e.strftime('%B %-d, %Y')}"
        end
        time_line = "#{format_time.call(s)} - #{format_time.call(e)}"
        return h.safe_join([ date_line, h.tag.br, time_line, styled_tz ])
      else
        # Same day: date on row 1, time range on row 2
        date_line = "#{full_day.call(s)}, #{full_date.call(s)}"
        same_exact_time = (s.hour == e.hour) && (s.min == e.min)
        time_line = if same_exact_time
          "#{format_time.call(s)}"
        else
          "#{format_time.call(s)} - #{format_time.call(e)}"
        end
        return h.safe_join([ date_line, h.tag.br, time_line, styled_tz ])
      end
    end

    # --------------------------------------------------
    # DIFFERENT DAY → date range + per-day time range
    # The event runs the same hours each day, so we show the date span and a
    # single start-end time (e.g. "Mon-Wed, Apr 21-23 @ 9 am - 4:30 pm PST")
    # rather than a continuous range that would imply an overnight event.
    # --------------------------------------------------
    if s.to_date != e.to_date
      date_part = if s.month == e.month && s.year == e.year
        "#{date.call(s)}-#{e.strftime('%-d')}"
      elsif s.year == e.year
        "#{date.call(s)} - #{date.call(e)}"
      else
        "#{s.strftime('%b %-d, %Y')} - #{e.strftime('%b %-d, %Y')}"
      end

      parts = []
      parts << "#{day.call(s)}-#{day.call(e)}, " if display_day
      parts << "#{date_part} @ " if display_date
      parts << "#{format_time.call(s)} - #{format_time.call(e)}"
      parts << tz_display
      return h.safe_join(parts)
    end

    # --------------------------------------------------
    # SAME DAY → one line unless times differ
    # --------------------------------------------------
    same_exact_time = (s.hour == e.hour) && (s.min == e.min)

    parts = []
    parts << "#{day.call(s)}, " if display_day
    parts << "#{date.call(s)} @ " if display_date

    if same_exact_time
      # Only one time
      parts << format_time.call(s)
    else
      s_hour = s.strftime("%-l")
      s_min  = s.strftime("%M")
      s_ampm = s.strftime("%P")

      e_hour = e.strftime("%-l")
      e_min  = e.strftime("%M")
      e_ampm = e.strftime("%P")

      hide_start_min  = (s_min == "00")
      hide_end_min    = (e_min == "00")
      hide_start_ampm = (s_ampm == e_ampm)

      # Start
      start_time = s_hour.dup
      start_time << ":#{s_min}" unless hide_start_min
      start_time << " #{s_ampm}" unless hide_start_ampm

      # End
      end_time = e_hour.dup
      end_time << ":#{e_min}" unless hide_end_min
      end_time << " #{e_ampm}"

      parts << "#{start_time} - #{end_time}"
    end

    parts << tz_display
    h.safe_join(parts)
  end

  # Date and time split across two lines for compact event cards — the day/date
  # on the first line and the start–end time (with zone) on the second, so a
  # narrow card never orphans the zone onto its own wrapped line. Returns a hash
  # of { date:, time: } strings, mirroring the formatting of #times.
  def card_datetime
    s = start_date.in_time_zone(Time.zone)
    e = (end_date || start_date).in_time_zone(Time.zone)

    format_time = lambda do |d|
      t = d.strftime("%-l").dup
      t << ":#{d.strftime('%M')}" unless d.strftime("%M") == "00"
      t << " #{d.strftime('%P')}"
      t
    end

    date_line =
      if s.to_date != e.to_date
        if s.month == e.month && s.year == e.year
          "#{s.strftime('%a')}-#{e.strftime('%a')}, #{s.strftime('%b %-d')}-#{e.strftime('%-d')}"
        elsif s.year == e.year
          "#{s.strftime('%a, %b %-d')} - #{e.strftime('%a, %b %-d')}"
        else
          "#{s.strftime('%a, %b %-d, %Y')} - #{e.strftime('%a, %b %-d, %Y')}"
        end
      else
        s.strftime("%a, %b %-d")
      end

    time_line =
      if s.hour == e.hour && s.min == e.min
        format_time.call(s)
      else
        start_time = s.strftime("%-l").dup
        start_time << ":#{s.strftime('%M')}" unless s.strftime("%M") == "00"
        start_time << " #{s.strftime('%P')}" unless s.strftime("%P") == e.strftime("%P")
        "#{start_time} - #{format_time.call(e)}"
      end

    { date: date_line, time: "#{time_line} #{s.strftime('%Z')}" }
  end

  # The template key the show page renders, which it interpolates into a partial
  # path. #preview renders unsaved, unvalidated attributes, so an unknown value
  # falls back to the legacy frame instead of raising MissingTemplate.
  def display_template
    Event::TEMPLATE_KEYS.include?(template) ? template : Event::TEMPLATE_NONE
  end

  # Whether the show page is wearing a branded frame. "none" is the frozen legacy
  # layout, so it keeps the orange/green buttons it shipped with; every other
  # template gets the gold brand CTA.
  def branded_page?
    display_template != Event::TEMPLATE_NONE
  end

  # Classes for the show page's calls to action (register, view ticket). Read off
  # the event rather than passed in as a view local so a Turbo re-render of the
  # registration section matches whichever page it lands in.
  def cta_classes(register: false)
    return h.brand_cta_classes(register: register, extra: "px-10 py-3 text-2xl") if branded_page?

    h.button_classes(register ? :accent : :success, size: nil, extra: "px-10 py-2 text-2xl uppercase")
  end

  def registration_close_visible?
    autoshow_registration_close && registration_close_date.present? && !ended?
  end

  # The hero's text column is left-aligned, so its actions line up with the title.
  def cta_align_class
    display_template == "hero" ? "items-start" : "items-center"
  end

  def ended_notice_classes
    tone = display_template == "hero" ? ENDED_NOTICE_ON_DARK : ENDED_NOTICE_ON_LIGHT
    [ ENDED_NOTICE_BASE, tone, ("font-display" if branded_page?) ].compact.join(" ")
  end

  # The legacy buttons carry the Telefon Bold face inline; the brand CTA gets it
  # from font-display, so this is nil there and the attribute is dropped.
  def cta_style
    LEGACY_CTA_FONT unless branded_page?
  end

  def labelled_cost(discount_cents: 0)
    return if cost_cents.blank?

    if discount_cents.to_i.positive?
      return "Cost: #{MoneyFormatter.dollars_from_cents([ cost_cents - discount_cents.to_i, 0 ].max)}"
    end

    return "Free event" if cost_cents.zero?

    "Cost: #{MoneyFormatter.dollars_from_cents(cost_cents)}"
  end

  private

  # The pending-condition clause: names payment and/or the drip date, the date only
  # while it's still in the future (never one that has already passed).
  def videoconference_pending_reveal_phrase(payment_pending: false)
    reveal = object.videoconference_details_available_from
    date_clause = "on #{DripDate.label(reveal)}" if reveal.present? && Time.current < reveal

    if payment_pending && date_clause
      "once your payment is on file and the link unlocks #{date_clause}"
    elsif payment_pending
      "once your payment is on file"
    elsif date_clause
      date_clause
    else
      "once the link is available"
    end
  end

  # The videoconference connection block (join link, meeting ID/code, passcode)
  # as plain text for embedding in calendar entries. Nil when there's no link.
  # Whether it's actually embedded is the caller's call (see #calendar_links).
  def videoconference_calendar_details
    return if videoconference_url.blank?

    lines = [ "Join on #{videoconference_domain}: #{videoconference_url}" ]
    if (room = videoconference_room)
      lines << "#{room[:label]}: #{room[:value]}"
    end
    lines << "Passcode: #{videoconference_passcode}" if videoconference_passcode.present?
    lines.join("\n")
  end

  # Group Zoom meeting-ID digits the way Zoom's own UI does so they're easy to
  # read aloud/type (e.g. "88285411273" → "882 8541 1273"). Unknown lengths are
  # returned unchanged.
  def format_zoom_meeting_id(id)
    case id.length
    when 11 then id.sub(/\A(\d{3})(\d{4})(\d{4})\z/, '\1 \2 \3')
    when 10 then id.sub(/\A(\d{3})(\d{3})(\d{4})\z/, '\1 \2 \3')
    else id
    end
  end

  def header_image
    return unless object.rhino_header.body.present?

    # embeds returns ActiveStorage::Attached::Many; find first image blob
    object.rhino_header.embeds.blobs.find { |blob| blob.image? }
  end
end
