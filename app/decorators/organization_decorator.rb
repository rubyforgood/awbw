class OrganizationDecorator < ApplicationDecorator
  # Canonical program status => DomainTheme colour key. Keeping these as theme
  # keys means the palette lives in DomainTheme::COLORS (green / blue / purple —
  # amber is reserved for warnings) rather than hard-coded utilities here.
  PROGRAM_STATUS_THEME_KEYS = {
    new: :program_new,
    ongoing: :program_ongoing,
    reinstated: :program_reinstated
  }.freeze

  # Normalize a FacilitatorProgramStatus, a :new/:ongoing/:reinstated symbol, or a
  # "New"/"Ongoing"/"Reinstate" string to the canonical symbol; nil if unrecognized.
  def self.program_status_key(status)
    status = status.status if status.respond_to?(:status)
    return if status.blank?

    key = status.to_s.downcase.start_with?("reinstat") ? :reinstated : status.to_s.downcase.to_sym
    key if PROGRAM_STATUS_THEME_KEYS.key?(key)
  end

  # Pill bg/text/border classes for a program status, built from the DomainTheme
  # swatch so the colours stay consistent with the rest of the app.
  def self.program_status_classes(status)
    key = program_status_key(status)
    return unless key

    theme_key = PROGRAM_STATUS_THEME_KEYS[key]
    [
      DomainTheme.bg_class_for(theme_key, intensity: 100),
      DomainTheme.text_class_for(theme_key, intensity: 700),
      DomainTheme.border_class_for(theme_key, intensity: 200)
    ].join(" ")
  end

  # Compact single-letter program-status badge (N / O / R) with the full label as
  # a tooltip. Defaults to this org's own year-anchored status; pass a precomputed
  # status on list pages (index / dashboard) to avoid loading affiliations per row.
  def program_status_badge(status = object.facilitator_program_status)
    key = self.class.program_status_key(status)
    return unless key

    # A FacilitatorProgramStatus explains its own verdict; anything else can only
    # name it.
    h.content_tag(:span, key.to_s.first.upcase,
                  title: status.respond_to?(:explanation) ? status.explanation : key.to_s.titleize,
                  class: "inline-flex shrink-0 items-center justify-center w-5 h-5 rounded-full border text-xs font-semibold #{self.class.program_status_classes(status)}")
  end

  def self.organization_type_options
    Organization::ORGANIZATION_TYPES.map do |type|
      [ type == Organization::ORGANIZATION_TYPE_OTHER ? "Other (specify below)" : type, type ]
    end
  end

  # Each phone numbered by its address's position on the edit form.
  def address_phones
    object.addresses.each_with_index.filter_map { |address, index| [ index + 1, address.phone ] if address.phone.present? }
  end

  # The stored organization_type, folding any value no longer offered (e.g. the
  # legacy "Other (please specify below)") into "Other" so the select can't
  # silently reclassify the org — see ORGANIZATION_TYPES. Blank stays blank.
  def organization_type_option
    return object.organization_type if object.organization_type.blank?
    return object.organization_type if Organization::ORGANIZATION_TYPES.include?(object.organization_type)

    Organization::ORGANIZATION_TYPE_OTHER
  end

  # The type as a short caption: an Other type shows its description, and a school says so.
  def organization_type_caption
    type = organization_type_option
    type = object.organization_type_other if type == Organization::ORGANIZATION_TYPE_OTHER && object.organization_type_other.present?
    [ type, ("School" if object.school?) ].compact_blank.join(" · ").presence
  end

  # Star marking a high-profile organization, shown next to the org name on list
  # pages (event dashboard, background reporting). Nil for ordinary orgs so it
  # renders nothing.
  def high_profile_icon
    return unless object.high_profile?

    h.content_tag(:i, "",
                  class: "fa-solid fa-gem shrink-0 text-purple-600",
                  title: "High-profile organization",
                  "aria-hidden": true)
  end

  def detail(length: nil)
    length ? description&.truncate(length) : description
  end

  def default_display_image
    return logo if respond_to?(:logo) && logo&.attached?
    "theme_default.png"
  end

  def title
    name
  end

  # [path, label] for the populations-served eyebrow, back to whichever page linked in.
  def breakdown_return_link(return_to)
    return [ h.edit_organization_path(object), "Edit #{name}" ] if return_to == "organization_edit"

    [ h.organization_path(object), name ]
  end

  # Breakdown rows (tag + primary/additional counts) for each searched tag, in search order.
  def tag_search_totals(tag_names)
    rows = object.active_facilitator_sector_breakdown + object.active_facilitator_age_group_breakdown
    by_name = rows.index_by { |row| row.tag.name.downcase }
    TagFilterable.parse_names(tag_names).filter_map { |name| by_name[name] }
  end

  def affiliated_since_date
    @affiliated_since_date ||= affiliations.minimum(:start_date)
  end

  def affiliation_end_date
    return nil if affiliations.active.exists?
    affiliations.maximum(:end_date)
  end

  def connected_since_display
    object.connected_on&.strftime("%b %Y") || ""
  end

  # "Facilitators since" — facilitators only, at month precision, since the exact
  # start/lapse month is the point. Blank when the org has never facilitated.
  def program_since_display(affiliations = object.affiliations)
    AffiliationPeriods.label(facilitations(affiliations), precision: :month) || ""
  end

  def program_since_date
    @program_since_date ||= facilitations.filter_map(&:start_date).min
  end

  # A grey secondary line under "Facilitators since", shown only when the earliest
  # affiliation start differs (by month/year) from the facilitator start — so the
  # two aren't redundant. Nil when they match or there's no affiliation date.
  def affiliated_since_note
    date = affiliated_since_date
    return nil if date.nil?
    return nil if program_since_date && date.beginning_of_month == program_since_date.beginning_of_month
    "Affiliated since #{date.strftime('%b %Y')}"
  end

  # Nil when the org connected the same month its facilitators started, so the two aren't redundant.
  def connected_since_note
    return if connected_on.nil?
    return if program_since_date && connected_on.beginning_of_month == program_since_date.beginning_of_month

    "Connected since #{connected_since_display}"
  end

  ORG_STATUS_BUCKET_LABELS = {
    active: "Active", upcoming: "Upcoming", formerly_active: "Formerly active", never_active: "Never active"
  }.freeze
  ORG_STATUS_BUCKET_THEMES = {
    active: :org_active, upcoming: :org_upcoming, formerly_active: :org_formerly_active, never_active: :org_never_active
  }.freeze

  # Derived purely from facilitator affiliations; the stored organization_status
  # never feeds into this (ADR-0001 D3). Upcoming (a facilitator scheduled but not
  # started) is distinct from Active and from a lapsed Formerly active.
  def organization_status_bucket
    facilitators = facilitations
    return :never_active if facilitators.none?
    return :active if facilitators.any?(&:active?)
    return :upcoming if facilitators.any?(&:upcoming?)
    :formerly_active
  end

  # Only used to flag where the legacy column disagrees with the affiliations.
  def stored_status_bucket
    OrganizationStatus.program_bucket(object.organization_status&.name)
  end

  # E.g. a stored "Active" on an org that never had a facilitator affiliation.
  # The legacy column has no Upcoming of its own, so a scheduled-but-not-started
  # program is fairly recorded as Pending (or blank/Unknown, which bucket with it).
  def legacy_status_mismatch?
    return stored_status_bucket != :never_active if organization_status_bucket == :upcoming

    organization_status_bucket != stored_status_bucket
  end

  # Upcoming is an admin-only distinction. Everyone else sees a program that
  # hasn't started as plain "Inactive", neutral like Never active (it has never
  # facilitated), so a public-facing index reflects the state of the world today
  # rather than a scheduled future one. See ADR-0001 D3.
  PUBLIC_UPCOMING = { label: "Inactive", bucket: :never_active }.freeze

  def self.display_bucket(bucket, admin:)
    bucket == :upcoming && !admin ? PUBLIC_UPCOMING[:bucket] : bucket
  end

  def self.display_label(bucket, admin:)
    return PUBLIC_UPCOMING[:label] if bucket == :upcoming && !admin
    ORG_STATUS_BUCKET_LABELS.fetch(bucket)
  end

  def organization_status_label(admin: false)
    self.class.display_label(organization_status_bucket, admin: admin)
  end

  def self.status_classes_for_bucket(bucket)
    theme_key = ORG_STATUS_BUCKET_THEMES.fetch(bucket)
    [
      DomainTheme.bg_class_for(theme_key, intensity: 100),
      DomainTheme.text_class_for(theme_key, intensity: 700),
      DomainTheme.border_class_for(theme_key, intensity: 200)
    ].join(" ")
  end

  # Lets the edit form's Stimulus controller re-render the chip live without
  # hard-coding theme classes in JS. Takes the same admin flag as the server-side
  # chip so the live value can't disagree with the rendered one.
  def self.status_bucket_styles(admin: false)
    ORG_STATUS_BUCKET_LABELS.each_key.to_h do |bucket|
      [ bucket, { label: display_label(bucket, admin: admin),
                  classes: status_classes_for_bucket(display_bucket(bucket, admin: admin)) } ]
    end
  end

  def organization_status_classes(admin: false)
    self.class.status_classes_for_bucket(self.class.display_bucket(organization_status_bucket, admin: admin))
  end

  def organization_status_chip(data: {}, admin: false)
    h.content_tag(:span, organization_status_label(admin: admin),
                  data: data,
                  class: "inline-flex items-center rounded-full text-xs font-medium border px-2.5 py-0.5 #{organization_status_classes(admin: admin)}")
  end

  # Facilitator years, coloured by the org's status; falls back to the status
  # label when there are no facilitator years to show.
  def program_since_chip(years = program_since_display, admin: false)
    h.content_tag(:span, years.presence || organization_status_label(admin: admin),
                  class: "inline-flex items-center rounded-full text-xs font-medium border px-2.5 py-0.5 #{organization_status_classes(admin: admin)}")
  end

  # Reads the already-loaded affiliations, so a profile classifies many events
  # without an N+1. `date` may be a datetime (event.start_date is one).
  def facilitator_status_as_of(date)
    object.facilitator_program_status(as_of: date&.to_date)
  end

  def badges
    earliest = connected_on
    years = earliest ? (Time.zone.now.year - earliest.year) : nil
    badges = []
    badges << badge("Legacy Organization (10+ years)", :legacy_facilitator) if years && years >= 10
    badges << badge("Seasoned Organization (3-10 years)", :seasoned_facilitator) if years && years.between?(3, 9)
    badges << badge("New Organization (<3 years)", :new_facilitator) if years && years < 3
    badges << badge("Workshop Author", :workshops) if affiliated_workshops.published.exists?
    badges << badge("Workshop Logs", :workshop_logs) if workshop_logs.any?
    badges
  end

  # Keeps every active title per person so a facilitator's card also lists e.g. "Director".
  def active_affiliations_by_facilitator
    object.affiliations
          .select { |affiliation| affiliation.active? && affiliation.person }
          .sort_by { |affiliation| [ affiliation.person.first_name.to_s.downcase, affiliation.person.last_name.to_s.downcase ] }
          .group_by(&:person)
          .select { |_person, affiliations| affiliations.any?(&:facilitator?) }
  end

  # The sharing flags over a value the hero reads directly. The content sections
  # are left out: the controller already knows which of those the org hid and
  # whether each has anything to list.
  PROFILE_PIECE_FLAGS = %i[
    profile_show_email profile_show_phone profile_show_website
    profile_show_sectors profile_show_age_ranges
  ].freeze

  # Pieces the org turned off that still have something to show.
  def hidden_profile_pieces
    PROFILE_PIECE_FLAGS.reject { |flag| public_send(:"#{flag}?") }.select { |flag| profile_piece_content?(flag) }
  end

  private

  def profile_piece_content?(flag)
    case flag
    when :profile_show_email then email.present?
    when :profile_show_phone then phone_number.present?
    when :profile_show_website then website_link_url.present?
    when :profile_show_sectors then active_facilitator_sectors.any?
    when :profile_show_age_ranges then active_facilitator_age_groups.any?
    end
  end

  # The facilitator rows that record real facilitation. A zero-length (start ==
  # end) row is a no-show's deactivated stub, not a term served, so it feeds
  # neither "Facilitators since" nor the Active / Formerly active bucket —
  # matching FacilitatorProgramStatus (ADR-0001 D8a). Reads already-loaded
  # affiliations, so list pages can pass their preloaded ones.
  def facilitations(affiliations = object.affiliations)
    affiliations.select { |affiliation| affiliation.facilitator? && !affiliation.zero_length? }
  end

  def badge(label, key)
    {
      label: label,
      bg: DomainTheme.bg_class_for(key, intensity: 100),
      text: DomainTheme.text_class_for(key),
      border: DomainTheme.border_class_for(key)
    }
  end
end
