class PersonDecorator < ApplicationDecorator
  PROFILE_VISIBILITY_GROUPS = {
    "About you" => {
      profile_show_pronouns: "Pronouns",
      profile_show_credentials: "Credentials (like LCSW)",
      profile_show_member_since: "When you became a facilitator",
      profile_show_bio: "Bio",
      profile_show_affiliations: "Organizations",
      profile_show_sectors: "Sectors",
      profile_show_age_ranges: "Age ranges"
    },
    "How to reach you" => {
      profile_show_email: "Email",
      profile_show_phone: "Phone",
      profile_show_social_media: "Social media links"
    },
    "Your activity" => {
      profile_show_events_registered: "Events you attended",
      profile_show_workshops: "Workshops you wrote",
      profile_show_workshop_variations: "Workshop variations you wrote",
      profile_show_stories: "Stories you wrote or were featured in",
      profile_show_resources: "Resources you wrote"
    }
  }.freeze

  # "(w)" for work, "(p)" for personal — short enough to sit after an address.
  def self.email_type_abbreviation(type)
    "(#{type.first})" if type.in?(Person::CONTACT_TYPES)
  end

  def self.email_with_type(address, type)
    [ address, email_type_abbreviation(type) ].compact_blank.join(" ")
  end

  def title
    "#{first_name} #{last_name}"
  end

  # Admins get the email too, so two people sharing a name get different tabs.
  def page_title_label
    return h.person_name(object) unless h.allowed_to?(:full_name?, object)

    [ full_name_noting_deceased, (email unless PlaceholderEmail.match?(email)) ].compact_blank.join(" · ")
  end

  def detail(length: nil)
    text = affiliations.active.map { |affiliation| "#{affiliation.display_title}, #{affiliation.organization.name}" }.join(", ")
    length ? text&.truncate(length) : text
  end

  def primary_asset
    avatar
  end

  # Each address phone numbered by its address's position on the edit form, skipping
  # any already entered as a phone (compared by digits, so formatting doesn't matter).
  def address_phones
    addresses.each_with_index.filter_map do |address, index|
      [ index + 1, address.phone ] if unlisted_phone?(address.phone)
    end
  end

  # Each linked work address phone with its organization's name, skipping any already entered as a phone.
  def work_address_phones
    work_address_affiliations.filter_map do |affiliation|
      phone = affiliation.organization_address.phone
      [ affiliation.organization.name, phone ] if unlisted_phone?(phone)
    end
  end

  # Active affiliations pointing at one of their organization's addresses, one per address.
  def work_address_affiliations
    affiliations.active.where.not(organization_address_id: nil)
      .includes(:organization, :organization_address).order(:id).uniq(&:organization_address_id)
  end

  def multiple_unlocked_memberships?
    unlocked_membership_count > 1
  end

  def unlocked_membership_count
    if memberships.loaded?
      memberships.to_a.count { |membership| membership.locked_at.nil? }
    else
      memberships.unlocked.count
    end
  end

  # A merge can leave several logins on one person — flagged for admins on the profile
  # and edit pages. Ordered like Person#user, so the first is the one the profile shows.
  def user_accounts
    @user_accounts ||= User.where(person_id: id).order(updated_at: :desc, id: :desc).to_a
  end

  def multiple_user_accounts?
    user_accounts.size > 1
  end

  # Matches the logins deduper's pick (UserServices::DuplicateFinder): the most recent login that can sign in.
  def suggested_user_account
    user_accounts.find(&:has_access?) || user_accounts.first
  end

  # The subscriptions index filtered to this person's News (mailing-list) topic —
  # where mailing-list interest now lives since the person-level consent flag retired.
  def news_subscriptions_path
    h.topic_subscriptions_path(person_id: id, topic_subscription_type_id: TopicSubscriptionType.news&.id)
  end

  # Their name on the record, plus what the app calls them elsewhere when the two
  # differ — an admin reconciling a roster needs to recognise both.
  def full_name_with_display_name
    return full_name.to_s.strip if name.to_s.strip == full_name.to_s.strip

    "#{full_name.to_s.strip} (#{name})"
  end

  # Share toggles for the public profile, in the order the "Hidden from profile" card lists them.
  PROFILE_PIECE_FLAGS = %i[
    profile_show_credentials profile_show_pronouns profile_show_member_since
    profile_show_email profile_show_phone profile_show_social_media
    profile_show_affiliations profile_show_sectors profile_show_age_ranges profile_show_bio
    profile_show_workshops profile_show_workshop_variations profile_show_stories
    profile_show_resources profile_show_events_registered
  ].freeze

  # The address shown on the person's profile — excludes the admin-only email_2.
  def profile_email
    object.email_on_file
  end

  # The login that signs in with this email column's address when it isn't linked to this person.
  def other_person_login(column)
    address = object.public_send(column).presence
    return if address.blank? || PlaceholderEmail.match?(address)

    login = User.find_by(email: address)
    login unless login&.person_id == id
  end

  def profile_email_login?
    return false if user&.email.blank?

    profile_email.to_s.casecmp?(user.email)
  end

  def record_email_differs_from_login?
    return false if user&.email.blank?

    !object.email.to_s.casecmp?(user.email)
  end

  def profile_email_label
    profile_email_login? ? "primary · user account" : "primary"
  end

  def email_2_label
    [ "email2", email_2_type.presence ].compact.join(" · ")
  end

  def profile_phone
    phone_number.presence || user&.phone.presence
  end

  def social_media?
    [ linked_in_url, instagram_url, facebook_url, twitter_url, youtube_url ].any?(&:present?)
  end

  # Pieces the person turned off that have something to show; sections always count.
  def hidden_profile_pieces
    PROFILE_PIECE_FLAGS.reject { |flag| public_send(:"#{flag}?") }.select { |flag| profile_piece_content?(flag) }
  end

  def pronouns_display
    profile_show_pronouns ? pronouns : nil
  end

  def default_display_image
    return avatar if respond_to?(:avatar) && avatar&.attached?
    "missing.png"
  end

  # Org names where this person is currently an active facilitator. Filters the
  # affiliations in Ruby (rather than re-querying via the .facilitators.active
  # scopes) so list pages that preload `affiliations: :organization` pay no
  # per-row query cost.
  def active_facilitator_organization_names
    affiliations
      .select { |affiliation| affiliation.facilitator? && affiliation.active? }
      .filter_map { |affiliation| affiliation.organization&.name }
      .uniq
      .sort
  end

  def facilitation_end_date
    facilitator_affiliations = affiliations.facilitators
    return nil if facilitator_affiliations.active.exists?
    facilitator_affiliations.maximum(:end_date)
  end

  def member_since_year
    facilitator_since_date&.year
  end

  def member_since_earlier_than_facilitator_affiliations?
    earliest_facilitator = affiliations.facilitators.minimum(:start_date)
    member_since.present? && earliest_facilitator.present? && member_since.beginning_of_month < earliest_facilitator.beginning_of_month
  end

  def member_since_differs_from_facilitator_affiliations?
    earliest_facilitator = affiliations.facilitators.minimum(:start_date)
    member_since.present? && earliest_facilitator.present? && member_since.beginning_of_month != earliest_facilitator.beginning_of_month
  end

  def badges
    @badges ||= compute_badges
  end

  # What the event "Your event team" card shows, each piece gated by the person's
  # profile toggles. Computed from loaded associations so the roster avoids
  # per-person queries.
  def staff_card_organization
    affiliations.find { |affiliation| !affiliation.inactive? }&.organization
  end

  def staff_card_facilitator_since
    return unless profile_show_member_since?

    affiliations.select(&:facilitator?).filter_map(&:start_date).min
  end

  # Thresholds match compute_badges.
  def staff_card_experience
    since = staff_card_facilitator_since
    return unless since

    years = Date.current.year - since.year
    return [ :legacy_facilitator, "Legacy facilitator" ] if years >= 10
    return [ :seasoned_facilitator, "Seasoned facilitator" ] if years >= 3

    [ :new_facilitator, "New facilitator" ]
  end

  # Primary sector first, then alphabetical.
  def staff_card_sector_items
    return [] unless profile_show_sectors?

    sectorable_items.includes(:sector).sort_by { |item| [ item.is_primary? ? 0 : 1, item.sector&.name.to_s.downcase ] }
  end

  def staff_card_primary_age_groups
    profile_show_age_ranges? ? primary_age_groups : []
  end

  def staff_card_additional_age_groups
    profile_show_age_ranges? ? additional_age_groups : []
  end

  def facilitator_since_date
    @facilitator_since_date ||= begin
      facilitator_affiliations = affiliations.facilitators
      facilitator_affiliations.minimum(:start_date) || member_since
    end
  end

  def affiliated_since_date
    # Compute in Ruby from the (eager-loaded) association so list pages that
    # preload affiliations don't fire a MIN(start_date) query per row.
    # `.minimum` would ignore the loaded records and hit the DB every time.
    @affiliated_since_date ||= affiliations.filter_map(&:start_date).min
  end

  # Facilitator-since year for list pages — the Ruby (no per-row query) twin of
  # facilitator_since_date. Nil for someone who has never held a facilitator
  # affiliation, so the column can't show an unrelated affiliation/membership year
  # under a "Facilitator since" heading. For an actual facilitator whose rows carry
  # no start date, falls back to the legacy member_since like the edit form.
  def facilitator_since_year
    facilitator_affiliations = affiliations.select(&:facilitator?)
    return nil if facilitator_affiliations.none?

    (facilitator_affiliations.filter_map(&:start_date).min || member_since)&.year
  end

  # The person's facilitator standing for list display: Active if any facilitator
  # affiliation is current, Upcoming if one is scheduled but none active, otherwise
  # Inactive — which covers both a lapsed facilitator and someone who was never a
  # facilitator (neither is a currently-active facilitator).
  def facilitator_status_label
    facilitator_affiliations = affiliations.select(&:facilitator?)
    return "Active" if facilitator_affiliations.any?(&:active?)
    return "Upcoming" if facilitator_affiliations.any?(&:upcoming?)
    "Inactive"
  end

  def facilitator_since_range
    date_range_display(facilitator_since_date, facilitation_end_date, ended_title: "No active facilitator affiliations")
  end

  # A grey secondary line under "Facilitator since", shown only when the earliest
  # affiliation start differs (by month/year) from the facilitator start — so the
  # two aren't redundant. Nil when they match or there's no affiliation date.
  def affiliated_since_note
    date = affiliated_since_date
    return nil if date.nil?
    return nil if facilitator_since_date && date.beginning_of_month == facilitator_since_date.beginning_of_month
    "Affiliated since #{date.strftime('%b %Y')}"
  end

  private

  def unlisted_phone?(phone)
    return false if phone.blank?

    @listed_phone_digits ||= contact_methods.map { |contact_method| contact_method.value.to_s.gsub(/\D/, "") }.to_set
    !@listed_phone_digits.include?(phone.gsub(/\D/, ""))
  end

  def profile_piece_content?(flag)
    case flag
    when :profile_show_credentials then license_credentials.present?
    when :profile_show_pronouns then pronouns.present?
    when :profile_show_member_since then (facilitator_since_date || affiliated_since_date).present?
    when :profile_show_email then profile_email.present?
    when :profile_show_phone then profile_phone.present?
    when :profile_show_social_media then social_media?
    when :profile_show_age_ranges then primary_age_groups.any? || additional_age_groups.any?
    when :profile_show_bio then bio.present?
    else true
    end
  end

  def compute_badges
    earliest = facilitator_since_date
    years = earliest ? (Time.zone.now.year - earliest.year) : nil
    badges = []
    badges << badge("Legacy Facilitator (10+ years)", :legacy_facilitator) if years && years >= 10
    badges << badge("Seasoned Facilitator (3-10 years)", :seasoned_facilitator) if years && years.between?(3, 9)
    badges << badge("New Facilitator (<3 years)", :new_facilitator) if years && years < 3
    badges << badge("Spotlighted Facilitator", :spotlighted_facilitator) if stories_as_spotlighted_facilitator.published.exists?
    badges << badge("Events Attended", :events) if user&.events&.any?
    badges << badge("Workshop Author", :workshops) if workshops_as_author.published.exists?
    badges << badge("Workshop Variation Author", :workshop_variations) if workshop_variations_as_author.published.exists?
    badges << badge("Story Author", :stories) if stories_as_author.published.exists? || stories_as_co_author.published.exists?
    badges << badge("Community News Author", :community_news) if community_news_as_author.published.exists?
    badges << badge("Resource Author", :resources) if resources_as_author.published.exists?
    badges << badge("Video Author", :video_recordings) if video_recordings_as_author.published.exists?
    badges << badge("Sector Leader", :sectors) if sectorable_items.where(is_leader: true).any?
    badges << badge("Blog Contributor", :blog_contributor) if blog_contributor?
    if affiliated_since_date.present? && affiliated_since_date != facilitator_since_date
      badges << badge("Affiliated since #{affiliated_since_date.strftime('%B %Y')}", :affiliated_person)
    end
    badges
  end

  def date_range_display(since, ended, ended_title:)
    parts = []
    parts << h.content_tag(:i, "", class: "fa-solid fa-circle-xmark text-red-400 mr-1", title: ended_title) if ended
    parts << (since&.strftime("%b %Y") || "—")
    parts << " – #{ended.strftime('%b %Y')}" if ended
    h.safe_join(parts)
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
