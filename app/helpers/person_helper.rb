module PersonHelper
  # Takes a Person or a User (resolved to their person); any other record keeps its own name.
  def person_name(record)
    person = record.is_a?(User) ? record.person : record
    return record&.name unless person.is_a?(Person)

    allowed_to?(:full_name?, person) ? person.full_name : person.name
  end

  def person_profile_button(person, truncate_at: nil, subtitle: nil, display_name: nil, data: {}, inactive: false, tint: nil, path_params: {}, width_class: "w-full", compact: false)
    # Compact mode shrinks the whole control (padding, avatar, type) for dense
    # tables like the registrants roster where horizontal space is at a premium.
    padding = compact ? "px-2 py-1" : "px-4 py-2"
    avatar_size = compact ? "w-6 h-6" : "w-10 h-10"
    initial_text_size = compact ? "text-xs" : "text-lg"
    name_text_size = compact ? "text-xs" : ""

    palette = person_button_palette(tint:, inactive:)
    shadow = tint ? "shadow-none" : "shadow-sm"

    full_name = display_name || person_name(person) || person.to_s
    hover_title = [ full_name, subtitle ].compact_blank.join(" — ")

    # Only touch person.user when the viewer is actually allowed to see a pending
    # email change — this keeps the button from firing an N+1 :user lookup per row
    # for anonymous/public viewers on people-heavy pages (e.g. organizations#show).
    unconfirmed_email = person.user&.unconfirmed_email if allowed_to?(:show_email_change?, person)
    show_email_change = unconfirmed_email.present?

    snapshot_link = person_snapshot_link(person, link_class: "absolute top-1 right-1 z-10")

    card = link_to person_path(person, **path_params),
                  data: { turbo_prefetch: false }.merge(data),
                  title: hover_title,
                  class: "group flex items-center gap-2
                          #{padding} #{snapshot_link ? "pr-8" : ""} #{palette[:hover_bg]}
                          transition-colors duration-200
                          font-medium leading-none" do
      person = person.decorate

      # --- Avatar ---
      avatar = if person.avatar.present?
        image_tag person.avatar.variant(:thumbnail),
                  class: "#{avatar_size} rounded-full object-cover border border-gray-300 shadow-sm flex-shrink-0"
      else
        content_tag(:span, person_name(person).to_s.first.to_s.upcase,
                    class: "#{avatar_size} rounded-full flex items-center justify-center
                            bg-sky-200 text-sky-700 font-bold #{initial_text_size}
                            border border-sky-300 shadow-sm flex-shrink-0")
      end

      display_name = display_name || person_name(person).to_s
      display_name = truncate(display_name, length: truncate_at) if truncate_at

      name = content_tag(
        :span,
        display_name,
        class: "font-semibold #{name_text_size} #{palette[:text]} truncate"
      )

      text_block = content_tag(
        :div,
        name + person_button_subtitle(subtitle),
        class: "flex flex-col leading-tight text-left min-w-0"
      )

      stack_warning = snapshot_link && !compact
      warning_position = stack_warning ? "absolute right-1 bottom-1 w-7 text-center text-sm" : "flex-shrink-0 ml-auto"

      warning_tag = if show_email_change
        content_tag(:span,
                    tag.i(class: "fa-solid fa-triangle-exclamation"),
                    class: "text-yellow-500 #{warning_position}",
                    data: { testid: "pending-email-warning" },
                    title: "Email change to #{unconfirmed_email} awaiting confirmation. " \
                           "Only the person and admins can see this; it is hidden from other profile visitors.")
      else
        "".html_safe
      end

      avatar + text_block + warning_tag
    end

    content_tag(:div, safe_join([ card, snapshot_link ].compact),
                class: "relative #{width_class}
                        border #{palette[:border]} #{palette[:bg]} rounded-lg #{shadow}
                        overflow-hidden")
  end

  # TODO: drop `turbo: true` once the event registration edit page is refactored
  # away from one full-page form into sections with their own live updates.
  def person_snapshot_link(person, link_class: nil, data: {}, compact: false)
    return unless allowed_to?(:snapshot?, person)

    size = compact ? "h-5 w-5" : "h-7 w-7"
    icon_size = compact ? "text-2xs" : "text-sm"

    link_to person_snapshot_path(person),
            data: { turbo: true, turbo_stream: true }.merge(data),
            title: "Snapshot",
            aria: { label: "Snapshot for #{person_name(person)}" },
            class: "inline-flex #{size} items-center justify-center rounded-full bg-blue-100 text-blue-700 transition-colors duration-200 hover:bg-blue-200 hover:text-blue-800 #{link_class}".strip do
      tag.i(class: "fa-solid fa-window-restore #{icon_size}")
    end
  end

  # A person card that links to the person's edit page instead of their profile,
  # for admin-facing contexts. No avatar — an uppercase "Edit" tag reads before
  # the name (layout: :prefix, "EDIT Jane Doe" on one line) or stacked above it
  # (layout: :eyebrow), or left off (layout: :plain). An optional subtitle (e.g. the person's email) renders on
  # its own line below, mirroring person_profile_button. Admin-facing, so it shows
  # the full name — the person's display-name preference (first-name-only, etc.)
  # governs public credits, not what an admin sees here.
  def person_edit_button(person, layout: :prefix, truncate_at: nil, subtitle: nil, display_name: nil, data: {}, inactive: false, tint: nil, path_params: {}, width_class: "w-full", compact: false, show_title: true, new_tab: false)
    padding = compact ? "px-2 py-1" : "px-4 py-2"
    name_text_size = compact ? "text-xs" : "text-sm"

    palette = person_button_palette(tint:, inactive:)
    shadow = tint ? "shadow-none" : "shadow-sm"

    full_name = display_name || person.try(:full_name).presence || person.decorate.name.to_s
    full_name = truncate(full_name, length: truncate_at) if truncate_at
    hover_title = [ "Edit", full_name, subtitle ].compact_blank.join(" — ")

    snapshot_link = person_snapshot_link(
      person,
      compact: compact,
      link_class: compact ? "absolute top-0.5 right-0.5 z-10" : "absolute top-1 right-1 z-10"
    )

    card = link_to edit_person_path(person, **path_params),
                  data: { turbo_prefetch: false }.merge(data),
                  title: (hover_title if show_title),
                  target: ("_blank" if new_tab), rel: ("noopener" if new_tab),
                  class: "group flex items-center gap-2
                          #{padding} #{snapshot_link ? (compact ? "pr-7" : "pr-8") : ""} #{palette[:hover_bg]}
                          transition-colors duration-200
                          font-medium leading-none" do
      eyebrow = content_tag(:span, "Edit", class: "shrink-0 text-2xs text-gray-400 uppercase")
      name = content_tag(:span, full_name, class: "truncate font-semibold #{name_text_size} #{palette[:text]}")
      subtitle_tag = person_button_subtitle(subtitle)

      if layout == :plain
        content_tag(:div, safe_join([ name, subtitle_tag ]), class: "flex flex-col leading-tight text-left min-w-0")
      elsif layout == :eyebrow
        content_tag(:div, safe_join([ eyebrow, name, subtitle_tag ]), class: "flex flex-col leading-tight text-left min-w-0")
      else
        # Eyebrow to the left of a name/email column so the email reads parallel
        # below the name (not indented under the "Edit" tag).
        name_block = content_tag(:div, safe_join([ name, subtitle_tag ]), class: "flex flex-col leading-tight min-w-0")
        content_tag(:div, safe_join([ eyebrow, name_block ]), class: "flex items-baseline gap-1.5 text-left min-w-0")
      end
    end

    content_tag(:div, safe_join([ card, snapshot_link ].compact),
                class: "relative #{width_class}
                        border #{palette[:border]} #{palette[:bg]} rounded-lg #{shadow}
                        overflow-hidden")
  end

  # A compact card button for a user account — the actor behind created_by/
  # updated_by audit credits, which reference a User (not a domain person), so it
  # links to the user's show page. Rendered as a people-themed pill rather than an
  # inline underline. The user show page is admin-only, so non-admin viewers get
  # the plain name instead of a link they couldn't follow.
  def user_button(user, compact: true, data: {})
    name = user.try(:full_name).presence || user.try(:name).presence || user.email
    return content_tag(:span, name, class: "font-medium text-gray-700") unless allowed_to?(:show?, user)

    palette = person_button_palette(tint: nil, inactive: false)
    padding = compact ? "px-2 py-1" : "px-4 py-2"
    name_size = compact ? "text-xs" : "text-sm"

    link_to user_path(user),
            data: { turbo_prefetch: false }.merge(data),
            title: name,
            class: "group inline-flex w-fit items-center gap-1.5 #{padding} rounded-lg border " \
                   "#{palette[:border]} #{palette[:bg]} #{palette[:hover_bg]} font-medium shadow-sm leading-none transition-colors duration-200" do
      content_tag(:span, name, class: "truncate font-semibold #{name_size} #{palette[:text]}")
    end
  end

  # Text-link sibling of user_button for the audit footer. Non-admin viewers, who
  # can't follow the admin-only user show page, get the plain name instead.
  def user_link(user, data: {})
    name = user.try(:full_name).presence || user.try(:name).presence || user.email
    return content_tag(:span, name, class: "font-medium text-gray-700") unless allowed_to?(:show?, user)

    link_to name, user_path(user),
            data: { turbo_prefetch: false }.merge(data),
            class: "font-medium text-indigo-600 hover:text-indigo-800 hover:underline"
  end

  # Memoized per person so a feed naming the same person on every row renders
  # (and queries) their card once.
  def facilitator_hover_card(person, header: false)
    @facilitator_hover_cards ||= {}
    @facilitator_hover_cards[[ person.id, header ]] ||=
      render("people/facilitator_hover_card", person: hover_card_person(person.id) || person, header: header)
  end

  # The copy of a person the controller preloaded for their hover card
  # (@hover_card_people, from HoverCardPeople), when there is one.
  def hover_card_person(id)
    @hover_card_people&.[](id) if id
  end

  # A piece the person hid (a `profile_show_*` flag turned off) stays visible to
  # them and to admins under the blue admin-or-owner wash. `flag` is a
  # `profile_show_*` attribute name (symbol).
  def profile_piece_shown?(person, flag)
    person.public_send(:"#{flag}?") || profile_piece_hidden_for_viewer?(person, flag)
  end

  def profile_piece_hidden_for_viewer?(person, flag)
    !person.public_send(:"#{flag}?") && allowed_to?(:own_record?, person)
  end

  # Opens on changelogs and communications; account and interaction noise start hidden.
  # Takes a person or an id, e.g. the "__ID__" placeholder of a navigate-select URL template.
  def person_activity_path(person)
    admin_activities_events_path(person_id: person, time_period: "all_time", audience: %w[visitors users staff], hide_account: "1", hide_interactions: "1")
  end

  def owner_and_admins_label(person)
    allowed_to?(:own_profile?, person) ? "Only visible to you and admins" : "Only visible to this person and admins"
  end

  def profile_hidden_icon
    tag.i(class: "admin-or-owner fa-solid fa-eye-slash text-xs #{profile_hidden_icon_class}", title: "Hidden from public")
  end

  def profile_hidden_wash_class
    "admin-or-owner #{DomainTheme.bg_class_for(:admin_or_owner, intensity: 100)} #{profile_hidden_border_class}"
  end

  # The wash alone, for a card that keeps its own border.
  def profile_hidden_card_bg_class
    "admin-or-owner #{DomainTheme.bg_class_for(:admin_or_owner, intensity: 100)}"
  end

  def profile_hidden_border_class
    DomainTheme.border_class_for(:admin_or_owner, intensity: 200)
  end

  def profile_hidden_text_class
    DomainTheme.text_class_for(:admin_or_owner)
  end

  def profile_hidden_icon_class
    DomainTheme.text_class_for(:admin_or_owner, intensity: 700)
  end

  def profile_hidden_section_class
    "rounded-xl border p-4 #{profile_hidden_wash_class}"
  end

  def profile_hidden_chip_class
    "inline-flex items-center gap-1.5 rounded-full border px-3 py-1 #{profile_hidden_wash_class} #{profile_hidden_text_class}"
  end

  # Blue admin-only wash for a card that keeps its own border.
  def admin_only_card_bg_class
    "admin-only #{DomainTheme.bg_class_for(:admin_only, intensity: 100)}"
  end

  # Blue admin-only pill for record data that lives only on the edit form and has
  # no public profile home (contact/identity extras, internal fields).
  def admin_only_chip_class
    "admin-only inline-flex items-center gap-1.5 rounded-full border border-blue-200 bg-blue-100 px-3 py-1 text-blue-900"
  end

  private

  # Shared color palette for the person profile/edit buttons, keyed off the same
  # tint/inactive options both accept.
  def person_button_palette(tint:, inactive:)
    if inactive
      { bg: "bg-gray-100", hover_bg: "hover:bg-gray-200", text: "text-gray-400", border: "border-gray-300" }
    elsif tint == :facilitator
      { bg: "bg-purple-100", hover_bg: "hover:bg-purple-200", text: "text-gray-800", border: "border-purple-300" }
    elsif tint == :facilitator_light
      { bg: "bg-purple-50", hover_bg: "hover:bg-purple-100", text: "text-gray-800", border: "border-purple-200" }
    elsif tint == :nonfac
      { bg: "bg-blue-100", hover_bg: "hover:bg-blue-200", text: "text-gray-800", border: "border-blue-300" }
    elsif tint == :nonfac_light
      { bg: "bg-blue-50", hover_bg: "hover:bg-blue-100", text: "text-gray-800", border: "border-blue-200" }
    elsif tint == :muted
      { bg: "bg-white", hover_bg: "hover:bg-gray-50", text: DomainTheme.text_class_for(:people), border: "border-gray-300" }
    else
      { bg: DomainTheme.bg_class_for(:people, intensity: 100), hover_bg: DomainTheme.bg_class_for(:people, intensity: 100, hover: true), text: DomainTheme.text_class_for(:people), border: DomainTheme.border_class_for(:people) }
    end
  end

  def person_button_subtitle(subtitle)
    return "".html_safe if subtitle.blank?

    "<!--email_off-->".html_safe +
      content_tag(:span, subtitle, class: "text-xs text-gray-500 font-normal truncate") +
      "<!--email_on-->".html_safe
  end
end
