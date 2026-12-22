module OrganizationHelper
  def organization_profile_button(organization, truncate_at: nil, subtitle: nil, caption: nil, label: nil, data: {}, inactive: false, tint: nil, compact: false)
    # Compact mode shrinks the control to roughly a text input's height, for use
    # inline beside form fields (e.g. the affiliation editor rows).
    padding = compact ? "px-3 py-1" : "px-4 py-2"
    avatar_size = compact ? "w-8 h-8" : "w-10 h-10"
    initial_text_size = compact ? "text-sm" : "text-lg"

    if inactive
      bg = "bg-gray-100"
      hover_bg = "hover:bg-gray-200"
      text = "text-gray-400"
      border = "border-gray-300"
    elsif tint == :facilitator
      bg = "bg-purple-100"
      hover_bg = "hover:bg-purple-200"
      text = "text-gray-800"
      border = "border-purple-300"
    elsif tint == :facilitator_light
      bg = "bg-purple-50"
      hover_bg = "hover:bg-purple-100"
      text = "text-gray-800"
      border = "border-purple-200"
    elsif tint == :nonfac
      bg = "bg-blue-100"
      hover_bg = "hover:bg-blue-200"
      text = "text-gray-800"
      border = "border-blue-300"
    elsif tint == :nonfac_light
      bg = "bg-blue-50"
      hover_bg = "hover:bg-blue-100"
      text = "text-gray-800"
      border = "border-blue-200"
    elsif tint == :muted
      bg = "bg-white"
      hover_bg = "hover:bg-gray-50"
      text = DomainTheme.text_class_for(:organizations)
      border = "border-gray-300"
    else
      bg = DomainTheme.bg_class_for(:organizations, intensity: 100)
      hover_bg = DomainTheme.bg_class_for(:organizations, intensity: 100, hover: true)
      text = DomainTheme.text_class_for(:organizations)
      border = DomainTheme.border_class_for(:organizations)
    end
    shadow = tint ? "shadow-none" : "shadow-sm"

    hover_title = [ organization.name, subtitle ].compact_blank.join(" — ")

    snapshot_link = organization_snapshot_link(
      organization,
      compact: compact,
      link_class: compact ? "absolute top-0.5 right-0.5 z-10" : "absolute top-1 right-1 z-10"
    )

    card = link_to organization_path(organization),
                  data: { turbo_prefetch: false }.merge(data),
                  title: hover_title,
                  class: "group flex items-center gap-2
                          #{padding} #{snapshot_link ? (compact ? "pr-7" : "pr-10") : ""} #{hover_bg}
                          transition-colors duration-200
                          font-medium leading-none" do
      # --- Logo ---
      logo = if organization.respond_to?(:logo) && organization.logo.attached?
        image_tag organization.logo,
                  class: "#{avatar_size} rounded-full object-cover border border-gray-300 shadow-sm flex-shrink-0"
      else
        content_tag(:span, organization.name.first.upcase,
                    class: "#{avatar_size} rounded-full flex items-center justify-center
                            #{DomainTheme.bg_class_for(:organizations, intensity: 200)} #{DomainTheme.text_class_for(:organizations, intensity: 700)} font-bold #{initial_text_size}
                            border #{DomainTheme.border_class_for(:organizations, intensity: 300)} shadow-sm flex-shrink-0")
      end

      display_name = truncate_at ? truncate(organization.name.to_s, length: truncate_at) : organization.name.to_s

      name = content_tag(
        :span,
        display_name,
        class: "font-semibold #{text} truncate"
      )

      subtitle_tag = if subtitle.present?
        content_tag(:span, subtitle, class: "text-xs text-gray-500 font-normal truncate")
      else
        "".html_safe
      end

      caption_tag = if caption.present?
        content_tag(:span, caption, class: "mt-0.5 text-2xs text-gray-500 font-normal truncate")
      else
        "".html_safe
      end

      text_block = content_tag(
        :div,
        name + subtitle_tag + caption_tag,
        class: "flex flex-col leading-tight text-left min-w-0"
      )

      label_tag = if label.present?
        content_tag(:span, label,
                    class: "absolute right-1 #{snapshot_link ? "bottom-1" : "top-1"} px-1.5 py-0.5 rounded text-2xs font-semibold bg-gray-200 text-gray-600")
      else
        "".html_safe
      end

      label_tag + logo + text_block
    end

    content_tag(:div, safe_join([ card, snapshot_link ].compact),
                class: "relative w-full
                        border #{border} #{bg} rounded-lg #{shadow}
                        overflow-hidden")
  end

  def organization_snapshot_link(organization, link_class: nil, data: {}, compact: false)
    return unless allowed_to?(:snapshot?, organization)

    snapshot_link(organization_snapshot_path(organization), name: organization.name, link_class:, data:, compact:)
  end

  def organization_row_id(organization) = "organization-row-#{organization.id}"

  def organization_highlighted?(organization)
    organization.present? && params[SnapshotReturnPath::HIGHLIGHT].to_s == organization.id.to_s
  end

  # The eyebrow label and path back to the page the snapshot was opened on, with the organization's row highlighted.
  def organization_snapshot_return_link(organization)
    origin = SnapshotReturnPath.local_path(params[:return_path])
    return [ "#{organization.name} snapshot", organization_snapshot_path(organization) ] unless origin

    [ "Back", SnapshotReturnPath.highlighting(origin, organization.id, anchor: organization_row_id(organization)) ]
  end

  def organization_activity_path(organization)
    admin_activities_events_path(organization_id: organization, time_period: "all_time", audience: %w[visitors users staff], hide_account: "1", hide_interactions: "1")
  end

  # The wash for a card holding what an org hid from its profile. The person twin
  # (profile_hidden_wash_class) is violet because the owner sees it too; an org has
  # no owner, so this one is the admin-only blue the org's lock chips already use.
  def org_hidden_wash_class
    "admin-only #{DomainTheme.bg_class_for(:admin_only, intensity: 100)} #{org_hidden_border_class}"
  end

  def org_hidden_border_class
    DomainTheme.border_class_for(:admin_only, intensity: 200)
  end

  def org_hidden_text_class
    DomainTheme.text_class_for(:admin_only)
  end

  def org_hidden_icon_class
    DomainTheme.text_class_for(:admin_only, intensity: 700)
  end
end
